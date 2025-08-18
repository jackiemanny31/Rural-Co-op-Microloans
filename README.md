# 🌾 Rural Co-op Microloans

A decentralized microloan system built on Stacks blockchain for rural cooperatives. Enable community-driven lending with transparent governance and credit scoring.

## 🚀 Features

- 👥 **Cooperative Membership**: Join with initial contribution
- 💰 **Pool Contributions**: Add funds to the lending pool
- 📋 **Loan Requests**: Request microloans with voting approval
- 🗳️ **Democratic Voting**: Members vote on loan approvals
- 📊 **Credit Scoring**: Dynamic credit scores based on repayment history
- ⏰ **Installment Payments**: 6-installment repayment schedule
- 🛡️ **Default Management**: Automatic default handling for overdue loans

## 📖 Usage

### Join the Cooperative

```clarity
(contract-call? .rural-co-op-microloans join-cooperative u1000000)
```

### Contribute to Pool

```clarity
(contract-call? .rural-co-op-microloans contribute-to-pool u500000)
```

### Request a Loan

```clarity
(contract-call? .rural-co-op-microloans request-loan u2000000 u1008)
```

### Vote on Loan Proposals

```clarity
(contract-call? .rural-co-op-microloans vote-on-loan u1 true)
```

### Approve Loan (after voting period)

```clarity
(contract-call? .rural-co-op-microloans approve-loan u1)
```

### Make Repayments

```clarity
(contract-call? .rural-co-op-microloans make-repayment u1 u1)
```

## 📊 Read-Only Functions

### Get Member Information

```clarity
(contract-call? .rural-co-op-microloans get-member-by-address 'SP1234...)
(contract-call? .rural-co-op-microloans get-member-stats 'SP1234...)
```

### Get Loan Details

```clarity
(contract-call? .rural-co-op-microloans get-loan u1)
(contract-call? .rural-co-op-microloans get-loan-installment u1 u1)
```

### Check Pool Status

```clarity
(contract-call? .rural-co-op-microloans get-pool-balance)
(contract-call? .rural-co-op-microloans get-cooperative-stats)
```

## 🏗️ Contract Architecture

### Data Structures

- **Members**: Store member profiles with credit scores and contribution history
- **Loans**: Track loan details, voting results, and repayment status
- **Repayment Schedule**: Manage 6-installment repayment plans
- **Voting**: Democratic approval process for loan requests

### Key Parameters

- **Base Interest Rate**: 5% (500 basis points)
- **Minimum Credit Score**: 50
- **Voting Duration**: 1008 blocks (~7 days)
- **Installments**: 6 equal payments
- **Max Loan**: 80% of total pool balance

### Credit Scoring

- New members start with score 70
- +5 points for each successful repayment
- -30 points for loan defaults
- Higher scores get better interest rates

## 🔧 Development

### Prerequisites

- [Clarinet](https://docs.hiro.so/stacks/clarinet)
- Node.js for testing

### Setup

```bash
clarinet check
npm install
npm test
```

### Testing

Run the complete test suite:

```bash
clarinet test
```

## 🌟 Smart Contract Flow

1. **🏘️ Join Cooperative** → Members join with initial contribution
2. **💵 Build Pool** → Members contribute additional funds
3. **📝 Request Loan** → Members request microloans
4. **🗳️ Community Vote** → Democratic approval process
5. **✅ Loan Approval** → Successful loans get funded
6. **💳 Repayment** → 6-installment repayment schedule
7. **📈 Credit Building** → Build credit through successful repayments

## 🔒 Security Features

- Member-only loan requests
- Voting-based approval system
- Credit score requirements
- Pool balance protection
- Default detection and penalties

## 📄 License

MIT License - Built for rural communities worldwide 🌍
