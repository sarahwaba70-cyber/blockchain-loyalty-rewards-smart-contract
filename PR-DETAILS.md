# Implement Merchant Rewards Gateway

This PR introduces the initial implementation of the Merchant Rewards Gateway smart contract for the Blockchain Loyalty Rewards ecosystem.

## Summary
- Adds comprehensive Clarity contract enabling:
  - Merchant registration with staking and KYB-like data fields
  - Reward rate configuration and updates
  - Issuance, redemption, and transfer of loyalty points
  - Customer transaction history and total balance tracking
  - Campaign creation with configurable bonus rates and budgets
  - Admin controls for pausing/unpausing and updating minimum stake
- Includes rate limiting and analytics placeholders for security and insights

## Details
- Contract: contracts/merchant-rewards-gateway.clar
- Key data maps: merchants, customer-balances, customer-total-balances, loyalty-campaigns
- Read-only endpoints for analytics and statistics
- Error handling and validation for safe operations

## Testing
- Validated with `clarinet check`
- Manual tests recommended:
  - Register a merchant and verify analytics map entries
  - Issue points to multiple customers and verify balances
  - Redeem points and check global and merchant totals
  - Transfer points between merchants
  - Create a loyalty campaign and validate stored data

## Security
- Rate limiting to prevent abuse
- Stake requirement to discourage spam merchants
- Contract pause mechanism for emergency response

## Next Steps
- Add unit tests in `tests/` directory
- Implement campaign bonus application in `issue-points`
- Expand analytics collection with real metrics
- Integrate with frontend wallet for customer interactions
