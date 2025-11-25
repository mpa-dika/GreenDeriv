# GreenDeriv Smart Contract

## Overview
GreenDeriv is a Clarity smart contract that implements complex derivative instruments based on carbon credit price movements on the Stacks blockchain.

## Features

### Core Functionality
1. **Create Derivative Positions**: Users can open LONG or SHORT positions on carbon credit prices
2. **Leverage Trading**: Support for up to 10x leverage
3. **Collateral Management**: Automatic collateral calculation and management
4. **Price Oracle**: Configurable price oracle for carbon credit prices
5. **Position Settlement**: Settle positions after expiry with profit/loss calculation
6. **Early Exit**: Close positions before expiry
7. **Liquidation System**: Liquidate undercollateralized positions with rewards for liquidators

### Key Parameters
- **Maximum Leverage**: 10x
- **Minimum Collateral Ratio**: 150%
- **Liquidation Reward**: 5% of position collateral
- **Maximum Positions per User**: 100

## Public Functions

### Price Management
- `update-carbon-price(new-price)`: Update carbon credit price (oracle only)
- `set-price-oracle(new-oracle)`: Set the price oracle address (owner only)

### Position Management
- `create-position(position-type, size, leverage, expiry-blocks)`: Create a new derivative position
- `settle-position(position-id)`: Settle position after expiry
- `close-position(position-id)`: Close position early
- `liquidate-position(position-id)`: Liquidate undercollateralized position

## Read-Only Functions
- `get-carbon-price()`: Get current carbon credit price
- `get-position(position-id)`: Get position details
- `get-user-positions(user)`: Get all positions for a user
- `get-tvl()`: Get total value locked in the contract
- `calculate-position-value(position-id)`: Calculate current position value
- `is-liquidatable(position-id)`: Check if position can be liquidated

## Position Types
- **LONG**: Profit when carbon credit price increases
- **SHORT**: Profit when carbon credit price decreases

## Error Codes
- `u100`: Not authorized
- `u101`: Invalid position
- `u102`: Insufficient collateral
- `u103`: Position not found
- `u104`: Position expired
- `u105`: Position not expired
- `u106`: Invalid price
- `u107`: Already settled
- `u108`: Invalid leverage
- `u109`: Transfer failed

## Usage Example

### Creating a Long Position
```clarity
(contract-call? .GreenDeriv create-position "LONG" u1000 u5 u144)
;; Creates a LONG position with 1000 units, 5x leverage, expiring in 144 blocks
```

### Settling a Position
```clarity
(contract-call? .GreenDeriv settle-position u1)
;; Settles position #1 after expiry
```

## Security Features
- Owner-only functions for critical operations
- Collateral requirements to prevent excessive risk
- Automatic liquidation system
- Input validation on all public functions
- Safe arithmetic operations

## Contract Status
✅ Successfully compiled with Clarity v3
✅ Ready for deployment on Stacks blockchain
