# UnifiedLiquidity

UnifiedLiquidity is a cross-chain automated market maker (AMM) liquidity pool that aggregates Bitcoin and Stacks ecosystem liquidity. Built with Clarity smart contracts on the Stacks blockchain, it enables decentralized trading with dynamic pricing and liquidity provision capabilities.

## Features

- **Cross-chain Liquidity Aggregation**: Bridges Bitcoin and Stacks ecosystem tokens through automated market making
- **Automated Market Maker**: Constant product formula (x * y = k) for price discovery
- **Liquidity Provision**: Users can provide liquidity and earn fees from trading activity
- **Dynamic Fee Structure**: 0.3% trading fee with configurable rates per pool
- **Slippage Protection**: Built-in slippage tolerance mechanisms for trades and liquidity operations
- **LP Token System**: Fungible LP tokens representing proportional pool ownership
- **Multi-pool Support**: Support for multiple token pairs with isolated liquidity pools
- **Cross-chain Bridge Ready**: Infrastructure prepared for Bitcoin-Stacks bridging functionality

## Technical Specifications

- **Blockchain**: Stacks
- **Language**: Clarity
- **Token Standard**: SIP-010 (Stacks Improvement Proposal 010)
- **Fee Rate**: 30 basis points (0.3%)
- **Minimum Liquidity**: 1,000 units
- **Architecture**: Automated Market Maker (AMM) with constant product formula

## Installation

### Prerequisites

- Node.js 18+ and npm
- [Clarinet CLI](https://docs.hiro.so/clarinet) for Stacks development
- Git

### Setup

1. Clone the repository:
```bash
git clone https://github.com/yourusername/UnifiedLiquidity.git
cd UnifiedLiquidity
```

2. Install dependencies:
```bash
cd UnifiedLiquidity_contract
npm install
```

3. Run tests:
```bash
npm run test
```

4. Watch mode for development:
```bash
npm run test:watch
```

## Usage Examples

### Creating a Liquidity Pool

```clarity
;; Create a new pool between two SIP-010 tokens
(contract-call? .UnifiedLiquidity create-pool
  .token-a .token-b
  u1000000 u2000000) ;; 1M token-a, 2M token-b
```

### Adding Liquidity

```clarity
;; Add liquidity to an existing pool
(contract-call? .UnifiedLiquidity add-liquidity
  .token-a .token-b
  u500000 u1000000  ;; desired amounts
  u450000 u900000)  ;; minimum amounts (slippage protection)
```

### Removing Liquidity

```clarity
;; Remove liquidity from a pool
(contract-call? .UnifiedLiquidity remove-liquidity
  .token-a .token-b
  u100000   ;; LP tokens to burn
  u95000    ;; minimum token-a expected
  u190000)  ;; minimum token-b expected
```

### Token Swapping

```clarity
;; Swap token-a for token-b
(contract-call? .UnifiedLiquidity swap-tokens
  .token-a .token-b
  u100000   ;; amount in
  u95000)   ;; minimum amount out
```

## Contract Functions Documentation

### Public Functions

#### `create-pool`
Creates a new liquidity pool for a token pair.

**Parameters:**
- `token-a-trait`: First token contract (SIP-010)
- `token-b-trait`: Second token contract (SIP-010)
- `amount-a`: Initial liquidity amount for token A
- `amount-b`: Initial liquidity amount for token B

**Returns:** `(response uint uint)` - LP tokens minted

#### `add-liquidity`
Adds liquidity to an existing pool.

**Parameters:**
- `token-a-trait`: First token contract
- `token-b-trait`: Second token contract
- `amount-a-desired`: Desired amount of token A
- `amount-b-desired`: Desired amount of token B
- `amount-a-min`: Minimum amount of token A (slippage)
- `amount-b-min`: Minimum amount of token B (slippage)

**Returns:** `(response {amount-a: uint, amount-b: uint, lp-amount: uint} uint)`

#### `remove-liquidity`
Removes liquidity from a pool by burning LP tokens.

**Parameters:**
- `token-a-trait`: First token contract
- `token-b-trait`: Second token contract
- `lp-amount`: Amount of LP tokens to burn
- `amount-a-min`: Minimum token A to receive
- `amount-b-min`: Minimum token B to receive

**Returns:** `(response {amount-a: uint, amount-b: uint} uint)`

#### `swap-tokens`
Swaps one token for another using the AMM.

**Parameters:**
- `token-in-trait`: Input token contract
- `token-out-trait`: Output token contract
- `amount-in`: Amount of input token
- `amount-out-min`: Minimum output amount (slippage)

**Returns:** `(response uint uint)` - Amount of tokens received

### Read-Only Functions

#### `get-pool-details`
Returns pool information for a token pair.

**Parameters:**
- `token-a`: First token principal
- `token-b`: Second token principal

**Returns:** Pool data including reserves, LP supply, and fee rate

#### `get-user-lp-balance`
Returns user's LP token balance for a specific pool.

**Parameters:**
- `user`: User's principal
- `token-a`: First token principal
- `token-b`: Second token principal

**Returns:** User's LP balance

#### `get-amount-out`
Calculates output amount for a given input in a swap.

**Parameters:**
- `amount-in`: Input amount
- `reserve-in`: Input token reserve
- `reserve-out`: Output token reserve

**Returns:** Expected output amount

#### `quote-add-liquidity`
Calculates required token B amount for adding liquidity with token A.

**Parameters:**
- `token-a`: First token principal
- `token-b`: Second token principal
- `amount-a`: Amount of token A

**Returns:** Required amount of token B

## Deployment Guide

### Local Development

1. Start Clarinet console:
```bash
clarinet console
```

2. Deploy contracts in the console:
```clarity
::deploy_contracts
```

3. Test contract functions:
```clarity
::get_contracts
(contract-call? .UnifiedLiquidity get-pool-details .token-a .token-b)
```

### Testnet Deployment

1. Configure `Clarinet.toml` with testnet settings
2. Deploy using Clarinet:
```bash
clarinet deploy --testnet
```

### Mainnet Deployment

1. Update `Clarinet.toml` for mainnet
2. Deploy with appropriate gas settings:
```bash
clarinet deploy --mainnet
```

## Security Notes

### Audit Considerations

- **Smart Contract Security**: This contract has not been audited. Use at your own risk.
- **Slippage Protection**: Always set appropriate minimum amounts to protect against MEV attacks
- **Front-running**: Be aware of potential front-running on public mempools
- **Pool Manipulation**: Large pools are more resistant to price manipulation

### Best Practices

1. **Start Small**: Begin with small amounts for testing
2. **Monitor Slippage**: Set conservative slippage tolerances
3. **Verify Addresses**: Always verify token contract addresses
4. **Check Pool Health**: Monitor pool reserves and activity
5. **Fee Awareness**: Understand that trading fees reduce returns

### Known Limitations

- **Square Root Approximation**: Uses simplified square root calculation
- **Integer Arithmetic**: All calculations use integer math (no decimals)
- **Cross-chain Features**: Bitcoin bridging functionality is prepared but not implemented
- **Oracle Dependency**: No external price oracle integration

## Error Codes

- `ERR-NOT-AUTHORIZED (100)`: Contract is disabled or unauthorized operation
- `ERR-INSUFFICIENT-FUNDS (101)`: Insufficient token balance
- `ERR-INVALID-AMOUNT (102)`: Invalid amount provided
- `ERR-POOL-NOT-EXISTS (103)`: Pool does not exist
- `ERR-SLIPPAGE-TOO-HIGH (104)`: Slippage tolerance exceeded
- `ERR-INVALID-PAIR (105)`: Invalid token pair
- `ERR-DIVISION-BY-ZERO (106)`: Mathematical division by zero

## Contributing

1. Fork the repository
2. Create a feature branch: `git checkout -b feature/new-feature`
3. Write tests for your changes
4. Ensure all tests pass: `npm run test`
5. Submit a pull request

## License

This project is licensed under the ISC License.

## Disclaimer

This software is provided "as is" without warranty of any kind. Users are responsible for their own due diligence and risk assessment. The developers are not liable for any losses incurred through the use of this software.