(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_AMOUNT (err u101))
(define-constant ERR_INSUFFICIENT_FUNDS (err u102))
(define-constant ERR_LOAN_NOT_FOUND (err u103))
(define-constant ERR_LOAN_ALREADY_EXISTS (err u104))
(define-constant ERR_MEMBER_NOT_FOUND (err u105))
(define-constant ERR_MEMBER_ALREADY_EXISTS (err u106))
(define-constant ERR_REPAYMENT_FAILED (err u107))
(define-constant ERR_LOAN_NOT_ACTIVE (err u108))
(define-constant ERR_VOTING_ENDED (err u109))
(define-constant ERR_ALREADY_VOTED (err u110))
(define-constant ERR_MINIMUM_VOTES_NOT_MET (err u111))
(define-constant ERR_INSURANCE_NOT_ACTIVE (err u112))
(define-constant ERR_CLAIM_ALREADY_PROCESSED (err u113))
(define-constant ERR_INVALID_COVERAGE_PERCENTAGE (err u114))

(define-data-var next-loan-id uint u1)
(define-data-var next-member-id uint u1)
(define-data-var total-pool-balance uint u0)
(define-data-var minimum-credit-score uint u50)
(define-data-var base-interest-rate uint u500)
(define-data-var voting-duration uint u1008)
(define-data-var insurance-pool-balance uint u0)
(define-data-var base-insurance-rate uint u300)
(define-data-var max-coverage-percentage uint u80)

(define-map members
    { member-id: uint }
    {
        address: principal,
        credit-score: uint,
        total-borrowed: uint,
        total-repaid: uint,
        active-loans: uint,
        join-block: uint,
        contribution: uint,
    }
)

(define-map member-lookup
    { address: principal }
    { member-id: uint }
)

(define-map loans
    { loan-id: uint }
    {
        borrower: principal,
        amount: uint,
        interest-rate: uint,
        duration-blocks: uint,
        start-block: uint,
        repaid-amount: uint,
        status: (string-ascii 20),
        votes-for: uint,
        votes-against: uint,
        voting-end-block: uint,
    }
)

(define-map member-contributions
    { member: principal }
    { amount: uint }
)

(define-map loan-votes
    {
        loan-id: uint,
        voter: principal,
    }
    {
        voted: bool,
        vote: bool,
    }
)

(define-map repayment-schedule
    {
        loan-id: uint,
        installment: uint,
    }
    {
        amount: uint,
        due-block: uint,
        paid: bool,
    }
)

(define-map loan-insurance
    { loan-id: uint }
    {
        insured: bool,
        premium-paid: uint,
        coverage-amount: uint,
        coverage-percentage: uint,
        premium-due-block: uint,
    }
)

(define-map insurance-claims
    { loan-id: uint }
    {
        claimed: bool,
        claim-amount: uint,
        claim-block: uint,
        processed: bool,
    }
)

(define-read-only (get-member (member-id uint))
    (map-get? members { member-id: member-id })
)

(define-read-only (get-member-by-address (address principal))
    (match (map-get? member-lookup { address: address })
        lookup-data (map-get? members { member-id: (get member-id lookup-data) })
        none
    )
)

(define-read-only (get-loan (loan-id uint))
    (map-get? loans { loan-id: loan-id })
)

(define-read-only (get-pool-balance)
    (var-get total-pool-balance)
)

(define-read-only (get-member-contribution (member principal))
    (default-to u0
        (get amount (map-get? member-contributions { member: member }))
    )
)

(define-read-only (calculate-interest-rate (credit-score uint))
    (if (>= credit-score u80)
        (var-get base-interest-rate)
        (if (>= credit-score u60)
            (+ (var-get base-interest-rate) u200)
            (+ (var-get base-interest-rate) u500)
        )
    )
)

(define-read-only (get-loan-installment
        (loan-id uint)
        (installment uint)
    )
    (map-get? repayment-schedule {
        loan-id: loan-id,
        installment: installment,
    })
)

(define-public (join-cooperative (initial-contribution uint))
    (let (
            (member-id (var-get next-member-id))
            (sender tx-sender)
        )
        (asserts! (is-none (map-get? member-lookup { address: sender }))
            ERR_MEMBER_ALREADY_EXISTS
        )
        (asserts! (> initial-contribution u0) ERR_INVALID_AMOUNT)

        (try! (stx-transfer? initial-contribution sender (as-contract tx-sender)))

        (map-set members { member-id: member-id } {
            address: sender,
            credit-score: u70,
            total-borrowed: u0,
            total-repaid: u0,
            active-loans: u0,
            join-block: stacks-block-height,
            contribution: initial-contribution,
        })

        (map-set member-lookup { address: sender } { member-id: member-id })
        (map-set member-contributions { member: sender } { amount: initial-contribution })

        (var-set next-member-id (+ member-id u1))
        (var-set total-pool-balance
            (+ (var-get total-pool-balance) initial-contribution)
        )

        (ok member-id)
    )
)

(define-public (contribute-to-pool (amount uint))
    (let (
            (sender tx-sender)
            (current-contribution (get-member-contribution sender))
        )
        (asserts! (is-some (map-get? member-lookup { address: sender }))
            ERR_MEMBER_NOT_FOUND
        )
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)

        (try! (stx-transfer? amount sender (as-contract tx-sender)))

        (map-set member-contributions { member: sender } { amount: (+ current-contribution amount) })

        (var-set total-pool-balance (+ (var-get total-pool-balance) amount))

        (ok true)
    )
)

(define-public (request-loan
        (amount uint)
        (duration-blocks uint)
    )
    (let (
            (loan-id (var-get next-loan-id))
            (sender tx-sender)
            (member-data (unwrap! (get-member-by-address sender) ERR_MEMBER_NOT_FOUND))
            (credit-score (get credit-score member-data))
            (interest-rate (calculate-interest-rate credit-score))
            (voting-end (+ stacks-block-height (var-get voting-duration)))
        )
        (asserts! (>= credit-score (var-get minimum-credit-score))
            ERR_UNAUTHORIZED
        )
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (> duration-blocks u0) ERR_INVALID_AMOUNT)
        (asserts! (<= amount (* (var-get total-pool-balance) u80 (/ u1 u100)))
            ERR_INSUFFICIENT_FUNDS
        )
        (asserts! (is-none (map-get? loans { loan-id: loan-id }))
            ERR_LOAN_ALREADY_EXISTS
        )

        (map-set loans { loan-id: loan-id } {
            borrower: sender,
            amount: amount,
            interest-rate: interest-rate,
            duration-blocks: duration-blocks,
            start-block: u0,
            repaid-amount: u0,
            status: "pending",
            votes-for: u0,
            votes-against: u0,
            voting-end-block: voting-end,
        })

        (var-set next-loan-id (+ loan-id u1))

        (ok loan-id)
    )
)

(define-public (vote-on-loan
        (loan-id uint)
        (vote bool)
    )
    (let (
            (sender tx-sender)
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (current-votes-for (get votes-for loan-data))
            (current-votes-against (get votes-against loan-data))
        )
        (asserts! (is-some (map-get? member-lookup { address: sender }))
            ERR_MEMBER_NOT_FOUND
        )
        (asserts! (<= stacks-block-height (get voting-end-block loan-data))
            ERR_VOTING_ENDED
        )
        (asserts! (is-eq (get status loan-data) "pending") ERR_LOAN_NOT_ACTIVE)
        (asserts!
            (is-none (map-get? loan-votes {
                loan-id: loan-id,
                voter: sender,
            }))
            ERR_ALREADY_VOTED
        )

        (map-set loan-votes {
            loan-id: loan-id,
            voter: sender,
        } {
            voted: true,
            vote: vote,
        })

        (if vote
            (map-set loans { loan-id: loan-id }
                (merge loan-data { votes-for: (+ current-votes-for u1) })
            )
            (map-set loans { loan-id: loan-id }
                (merge loan-data { votes-against: (+ current-votes-against u1) })
            )
        )

        (ok true)
    )
)

(define-public (approve-loan (loan-id uint))
    (let (
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (borrower (get borrower loan-data))
            (amount (get amount loan-data))
            (votes-for (get votes-for loan-data))
            (votes-against (get votes-against loan-data))
            (total-votes (+ votes-for votes-against))
        )
        (asserts! (is-eq (get status loan-data) "pending") ERR_LOAN_NOT_ACTIVE)
        (asserts! (> stacks-block-height (get voting-end-block loan-data))
            ERR_VOTING_ENDED
        )
        (asserts! (>= total-votes u3) ERR_MINIMUM_VOTES_NOT_MET)
        (asserts! (> votes-for votes-against) ERR_UNAUTHORIZED)
        (asserts! (>= (var-get total-pool-balance) amount) ERR_INSUFFICIENT_FUNDS)

        (try! (as-contract (stx-transfer? amount tx-sender borrower)))

        (map-set loans { loan-id: loan-id }
            (merge loan-data {
                status: "active",
                start-block: stacks-block-height,
            })
        )

        (let (
                (member-lookup-data (unwrap! (map-get? member-lookup { address: borrower })
                    ERR_MEMBER_NOT_FOUND
                ))
                (member-data (unwrap!
                    (map-get? members { member-id: (get member-id member-lookup-data) })
                    ERR_MEMBER_NOT_FOUND
                ))
            )
            (map-set members { member-id: (get member-id member-lookup-data) }
                (merge member-data {
                    active-loans: (+ (get active-loans member-data) u1),
                    total-borrowed: (+ (get total-borrowed member-data) amount),
                })
            )
        )

        (var-set total-pool-balance (- (var-get total-pool-balance) amount))
        (try! (create-repayment-schedule loan-id))

        (ok true)
    )
)

(define-private (create-repayment-schedule (loan-id uint))
    (let (
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (amount (get amount loan-data))
            (interest-rate (get interest-rate loan-data))
            (duration (get duration-blocks loan-data))
            (total-amount (+ amount (/ (* amount interest-rate) u10000)))
            (installments u6)
            (installment-amount (/ total-amount installments))
            (blocks-per-installment (/ duration installments))
        )
        (map-set repayment-schedule {
            loan-id: loan-id,
            installment: u1,
        } {
            amount: installment-amount,
            due-block: (+ stacks-block-height blocks-per-installment),
            paid: false,
        })
        (map-set repayment-schedule {
            loan-id: loan-id,
            installment: u2,
        } {
            amount: installment-amount,
            due-block: (+ stacks-block-height (* blocks-per-installment u2)),
            paid: false,
        })
        (map-set repayment-schedule {
            loan-id: loan-id,
            installment: u3,
        } {
            amount: installment-amount,
            due-block: (+ stacks-block-height (* blocks-per-installment u3)),
            paid: false,
        })
        (map-set repayment-schedule {
            loan-id: loan-id,
            installment: u4,
        } {
            amount: installment-amount,
            due-block: (+ stacks-block-height (* blocks-per-installment u4)),
            paid: false,
        })
        (map-set repayment-schedule {
            loan-id: loan-id,
            installment: u5,
        } {
            amount: installment-amount,
            due-block: (+ stacks-block-height (* blocks-per-installment u5)),
            paid: false,
        })
        (map-set repayment-schedule {
            loan-id: loan-id,
            installment: u6,
        } {
            amount: installment-amount,
            due-block: (+ stacks-block-height (* blocks-per-installment u6)),
            paid: false,
        })
        (ok true)
    )
)

(define-public (make-repayment
        (loan-id uint)
        (installment uint)
    )
    (let (
            (sender tx-sender)
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (schedule-data (unwrap!
                (map-get? repayment-schedule {
                    loan-id: loan-id,
                    installment: installment,
                })
                ERR_LOAN_NOT_FOUND
            ))
            (payment-amount (get amount schedule-data))
        )
        (asserts! (is-eq sender (get borrower loan-data)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status loan-data) "active") ERR_LOAN_NOT_ACTIVE)
        (asserts! (not (get paid schedule-data)) ERR_REPAYMENT_FAILED)

        (try! (stx-transfer? payment-amount sender (as-contract tx-sender)))

        (map-set repayment-schedule {
            loan-id: loan-id,
            installment: installment,
        }
            (merge schedule-data { paid: true })
        )

        (map-set loans { loan-id: loan-id }
            (merge loan-data { repaid-amount: (+ (get repaid-amount loan-data) payment-amount) })
        )

        (var-set total-pool-balance
            (+ (var-get total-pool-balance) payment-amount)
        )

        (let (
                (member-lookup-data (unwrap! (map-get? member-lookup { address: sender })
                    ERR_MEMBER_NOT_FOUND
                ))
                (member-data (unwrap!
                    (map-get? members { member-id: (get member-id member-lookup-data) })
                    ERR_MEMBER_NOT_FOUND
                ))
                (new-repaid (+ (get total-repaid member-data) payment-amount))
                (new-credit-score (if (>= (+ (get credit-score member-data) u5) u100)
                    u100
                    (+ (get credit-score member-data) u5)
                ))
            )
            (map-set members { member-id: (get member-id member-lookup-data) }
                (merge member-data {
                    total-repaid: new-repaid,
                    credit-score: new-credit-score,
                })
            )
        )

        (try! (check-loan-completion loan-id))

        (ok true)
    )
)

(define-private (check-loan-completion (loan-id uint))
    (let (
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (borrower (get borrower loan-data))
            (amount (get amount loan-data))
            (interest-rate (get interest-rate loan-data))
            (total-due (+ amount (/ (* amount interest-rate) u10000)))
            (repaid (get repaid-amount loan-data))
        )
        (if (>= repaid total-due)
            (begin
                (map-set loans { loan-id: loan-id }
                    (merge loan-data { status: "completed" })
                )
                (let (
                        (member-lookup-data (unwrap! (map-get? member-lookup { address: borrower })
                            ERR_MEMBER_NOT_FOUND
                        ))
                        (member-data (unwrap!
                            (map-get? members { member-id: (get member-id member-lookup-data) })
                            ERR_MEMBER_NOT_FOUND
                        ))
                    )
                    (map-set members { member-id: (get member-id member-lookup-data) }
                        (merge member-data { active-loans: (- (get active-loans member-data) u1) })
                    )
                )
                (ok true)
            )
            (ok false)
        )
    )
)

(define-public (default-loan (loan-id uint))
    (let (
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (borrower (get borrower loan-data))
            (overdue-block (+ (get start-block loan-data) (get duration-blocks loan-data) u1008))
        )
        (asserts!
            (or (is-eq tx-sender CONTRACT_OWNER) (is-eq tx-sender borrower))
            ERR_UNAUTHORIZED
        )
        (asserts! (is-eq (get status loan-data) "active") ERR_LOAN_NOT_ACTIVE)
        (asserts! (> stacks-block-height overdue-block) ERR_UNAUTHORIZED)

        (map-set loans { loan-id: loan-id }
            (merge loan-data { status: "defaulted" })
        )

        (let (
                (member-lookup-data (unwrap! (map-get? member-lookup { address: borrower })
                    ERR_MEMBER_NOT_FOUND
                ))
                (member-data (unwrap!
                    (map-get? members { member-id: (get member-id member-lookup-data) })
                    ERR_MEMBER_NOT_FOUND
                ))
                (new-credit-score (if (<= (- (get credit-score member-data) u30) u10)
                    u10
                    (- (get credit-score member-data) u30)
                ))
            )
            (map-set members { member-id: (get member-id member-lookup-data) }
                (merge member-data {
                    active-loans: (- (get active-loans member-data) u1),
                    credit-score: new-credit-score,
                })
            )
        )

        (ok true)
    )
)

(define-public (update-credit-score
        (member-address principal)
        (new-score uint)
    )
    (let (
            (member-lookup-data (unwrap! (map-get? member-lookup { address: member-address })
                ERR_MEMBER_NOT_FOUND
            ))
            (member-data (unwrap!
                (map-get? members { member-id: (get member-id member-lookup-data) })
                ERR_MEMBER_NOT_FOUND
            ))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (<= new-score u100) ERR_INVALID_AMOUNT)

        (map-set members { member-id: (get member-id member-lookup-data) }
            (merge member-data { credit-score: new-score })
        )

        (ok true)
    )
)

(define-public (withdraw-excess-funds (amount uint))
    (let (
            (sender tx-sender)
            (contribution (get-member-contribution sender))
            (available-for-withdrawal (/ contribution u2))
        )
        (asserts! (is-some (map-get? member-lookup { address: sender }))
            ERR_MEMBER_NOT_FOUND
        )
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (<= amount available-for-withdrawal) ERR_INSUFFICIENT_FUNDS)
        (asserts! (>= (var-get total-pool-balance) amount) ERR_INSUFFICIENT_FUNDS)

        (try! (as-contract (stx-transfer? amount tx-sender sender)))

        (map-set member-contributions { member: sender } { amount: (- contribution amount) })

        (var-set total-pool-balance (- (var-get total-pool-balance) amount))

        (ok true)
    )
)

(define-public (emergency-shutdown)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (ok true)
    )
)

(define-read-only (get-member-stats (address principal))
    (match (get-member-by-address address)
        member-data (ok {
            credit-score: (get credit-score member-data),
            total-borrowed: (get total-borrowed member-data),
            total-repaid: (get total-repaid member-data),
            active-loans: (get active-loans member-data),
            contribution: (get contribution member-data),
        })
        ERR_MEMBER_NOT_FOUND
    )
)

(define-read-only (get-cooperative-stats)
    (ok {
        total-pool: (var-get total-pool-balance),
        next-loan-id: (var-get next-loan-id),
        next-member-id: (var-get next-member-id),
        base-rate: (var-get base-interest-rate),
        min-credit: (var-get minimum-credit-score),
    })
)

(define-public (set-minimum-credit-score (new-score uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (<= new-score u100) ERR_INVALID_AMOUNT)
        (var-set minimum-credit-score new-score)
        (ok true)
    )
)

(define-public (set-base-interest-rate (new-rate uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (<= new-rate u2000) ERR_INVALID_AMOUNT)
        (var-set base-interest-rate new-rate)
        (ok true)
    )
)

(define-read-only (is-loan-overdue (loan-id uint))
    (match (map-get? loans { loan-id: loan-id })
        loan-data (let (
                (due-block (+ (get start-block loan-data) (get duration-blocks loan-data)))
                (amount (get amount loan-data))
                (interest-rate (get interest-rate loan-data))
                (total-due (+ amount (/ (* amount interest-rate) u10000)))
                (repaid (get repaid-amount loan-data))
            )
            (and
                (is-eq (get status loan-data) "active")
                (> stacks-block-height due-block)
                (< repaid total-due)
            )
        )
        false
    )
)

(define-read-only (calculate-insurance-premium
        (loan-amount uint)
        (coverage-percentage uint)
        (credit-score uint)
    )
    (let (
            (base-premium (/ (* loan-amount (var-get base-insurance-rate)) u10000))
            (coverage-multiplier (/ (* coverage-percentage u100) u10000))
            (risk-multiplier (if (>= credit-score u80)
                u100
                (if (>= credit-score u60)
                    u150
                    u200
                )
            ))
        )
        (/ (* base-premium coverage-multiplier risk-multiplier) u10000)
    )
)

(define-read-only (get-loan-insurance (loan-id uint))
    (map-get? loan-insurance { loan-id: loan-id })
)

(define-read-only (get-insurance-claim (loan-id uint))
    (map-get? insurance-claims { loan-id: loan-id })
)

(define-read-only (get-insurance-pool-balance)
    (var-get insurance-pool-balance)
)

(define-public (purchase-loan-insurance
        (loan-id uint)
        (coverage-percentage uint)
    )
    (let (
            (sender tx-sender)
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (member-data (unwrap! (get-member-by-address sender) ERR_MEMBER_NOT_FOUND))
            (loan-amount (get amount loan-data))
            (credit-score (get credit-score member-data))
            (coverage-amount (/ (* loan-amount coverage-percentage) u100))
            (premium (calculate-insurance-premium loan-amount coverage-percentage
                credit-score
            ))
            (premium-due-block (+ stacks-block-height u144))
        )
        (asserts! (is-eq sender (get borrower loan-data)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status loan-data) "pending") ERR_LOAN_NOT_ACTIVE)
        (asserts!
            (and (> coverage-percentage u0) (<= coverage-percentage (var-get max-coverage-percentage)))
            ERR_INVALID_COVERAGE_PERCENTAGE
        )
        (asserts! (is-none (map-get? loan-insurance { loan-id: loan-id }))
            ERR_LOAN_ALREADY_EXISTS
        )

        (try! (stx-transfer? premium sender (as-contract tx-sender)))

        (map-set loan-insurance { loan-id: loan-id } {
            insured: true,
            premium-paid: premium,
            coverage-amount: coverage-amount,
            coverage-percentage: coverage-percentage,
            premium-due-block: premium-due-block,
        })

        (var-set insurance-pool-balance
            (+ (var-get insurance-pool-balance) premium)
        )

        (ok true)
    )
)

(define-public (file-insurance-claim (loan-id uint))
    (let (
            (sender tx-sender)
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (insurance-data (unwrap! (map-get? loan-insurance { loan-id: loan-id })
                ERR_INSURANCE_NOT_ACTIVE
            ))
            (coverage-amount (get coverage-amount insurance-data))
        )
        (asserts! (is-eq sender (get borrower loan-data)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status loan-data) "defaulted") ERR_LOAN_NOT_ACTIVE)
        (asserts! (get insured insurance-data) ERR_INSURANCE_NOT_ACTIVE)
        (asserts! (is-none (map-get? insurance-claims { loan-id: loan-id }))
            ERR_CLAIM_ALREADY_PROCESSED
        )

        (map-set insurance-claims { loan-id: loan-id } {
            claimed: true,
            claim-amount: coverage-amount,
            claim-block: stacks-block-height,
            processed: false,
        })

        (ok true)
    )
)

(define-public (process-insurance-claim (loan-id uint))
    (let (
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR_LOAN_NOT_FOUND))
            (insurance-data (unwrap! (map-get? loan-insurance { loan-id: loan-id })
                ERR_INSURANCE_NOT_ACTIVE
            ))
            (claim-data (unwrap! (map-get? insurance-claims { loan-id: loan-id })
                ERR_LOAN_NOT_FOUND
            ))
            (borrower (get borrower loan-data))
            (coverage-amount (get coverage-amount insurance-data))
            (available-pool (var-get insurance-pool-balance))
        )
        (asserts!
            (or (is-eq tx-sender CONTRACT_OWNER) (is-eq tx-sender borrower))
            ERR_UNAUTHORIZED
        )
        (asserts! (get claimed claim-data) ERR_LOAN_NOT_FOUND)
        (asserts! (not (get processed claim-data)) ERR_CLAIM_ALREADY_PROCESSED)
        (asserts! (>= available-pool coverage-amount) ERR_INSUFFICIENT_FUNDS)

        (try! (as-contract (stx-transfer? coverage-amount tx-sender borrower)))

        (map-set insurance-claims { loan-id: loan-id }
            (merge claim-data { processed: true })
        )

        (var-set insurance-pool-balance (- available-pool coverage-amount))

        (ok true)
    )
)

(define-public (contribute-to-insurance-pool (amount uint))
    (let ((sender tx-sender))
        (asserts! (is-some (map-get? member-lookup { address: sender }))
            ERR_MEMBER_NOT_FOUND
        )
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)

        (try! (stx-transfer? amount sender (as-contract tx-sender)))

        (var-set insurance-pool-balance
            (+ (var-get insurance-pool-balance) amount)
        )

        (ok true)
    )
)

(define-public (set-insurance-parameters
        (new-base-rate uint)
        (new-max-coverage uint)
    )
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (<= new-base-rate u1000) ERR_INVALID_AMOUNT)
        (asserts! (<= new-max-coverage u100) ERR_INVALID_AMOUNT)
        (var-set base-insurance-rate new-base-rate)
        (var-set max-coverage-percentage new-max-coverage)
        (ok true)
    )
)
