# Auto-Share

## Auto Share Marketplace

A Clarity smart contract for managing fractional ownership of high-value vehicles on the Stacks blockchain.

## Overview

Auto Share Marketplace enables tokenized vehicle ownership by allowing vehicles to be listed on a decentralized marketplace where ownership is divided into transferable shares. This creates liquidity for high-value assets and enables collective ownership models.

## Features

- **Fractional Ownership**: Divide vehicle ownership into customizable share amounts
- **Share Transfers**: Peer-to-peer transfer of ownership shares
- **Vehicle Registry**: On-chain record of vehicles with VIN validation
- **Token Metadata**: Custom naming and metadata for each vehicle's shares
- **Administrative Controls**: Marketplace freeze capability and vehicle management
- **Event Logging**: Comprehensive on-chain event emission for tracking

## Architecture

The contract uses internal accounting rather than deploying separate fungible token contracts for each vehicle. This approach is more gas-efficient and compatible with Clarity's design constraints.

### Data Structures

| Map | Description |
|-----|-------------|
| `vehicle-details` | Stores vehicle metadata (VIN, manager, shares, token info) |
| `share-balances` | Tracks share ownership per vehicle per user |
| `vin-to-vehicle-id` | Prevents duplicate VINs and enables VIN lookups |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v0.31.1 or compatible
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for deployment)

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd auto-share-marketplace
```

2. Initialize Clarinet project (if not already):
```bash
clarinet new auto-share-marketplace
```

3. Add the contract to `contracts/` directory

4. Run checks:
```bash
clarinet check
```

5. Run tests:
```bash
clarinet test
```

## Usage

### Listing a Vehicle

Only the contract owner can list new vehicles:

```clarity
(contract-call? .auto-share-marketplace list-new-vehicle
  "1HGBH41JXMN109186"  ;; VIN (17 characters)
  'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM  ;; manager
  u1000000             ;; total shares
  "Tesla Model S 2024" ;; token name
  "TMS24"              ;; token symbol
  "https://example.com/metadata.json"  ;; metadata URI
)
```

### Transferring Shares

Any shareholder can transfer their shares:

```clarity
(contract-call? .auto-share-marketplace transfer-shares
  u1                   ;; vehicle ID
  u5000                ;; amount
  'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG  ;; recipient
)
```

### Querying Balances

```clarity
;; Get user's share balance for a vehicle
(contract-call? .auto-share-marketplace get-user-balance u1 'ST1PQHQKV...)

;; Get vehicle details
(contract-call? .auto-share-marketplace get-vehicle-details u1)

;; Look up vehicle by VIN
(contract-call? .auto-share-marketplace get-vehicle-id-by-vin "1HGBH41JXMN109186")
```

### Administrative Functions

```clarity
;; Freeze marketplace (prevents new listings)
(contract-call? .auto-share-marketplace set-marketplace-frozen true)

;; Update vehicle manager
(contract-call? .auto-share-marketplace update-vehicle-manager u1 'NEW_MANAGER)

;; Deactivate a vehicle
(contract-call? .auto-share-marketplace deactivate-vehicle u1)
```

## API Reference

### Public Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `list-new-vehicle` | vin, manager, total-shares, ft-name, ft-symbol, ft-metadata-uri | `(response uint uint)` | Lists a new vehicle (owner only) |
| `transfer-shares` | vehicle-id, amount, recipient | `(response bool uint)` | Transfers shares to another user |
| `set-marketplace-frozen` | freeze | `(response bool uint)` | Freezes/unfreezes marketplace (owner only) |
| `update-vehicle-manager` | vehicle-id, new-manager | `(response bool uint)` | Updates vehicle manager (owner only) |
| `deactivate-vehicle` | vehicle-id | `(response bool uint)` | Soft deletes a vehicle (owner only) |

### Read-Only Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `get-vehicle-details` | vehicle-id | `(optional {...})` | Returns vehicle metadata |
| `get-user-balance` | vehicle-id, owner | `uint` | Returns share balance |
| `get-total-vehicle-shares` | vehicle-id | `(optional uint)` | Returns total shares for vehicle |
| `get-last-vehicle-id` | — | `uint` | Returns latest vehicle ID |
| `get-vehicle-id-by-vin` | vin | `(optional uint)` | Looks up vehicle ID by VIN |
| `is-marketplace-frozen` | — | `bool` | Returns freeze status |
| `get-token-metadata` | vehicle-id | `(optional {...})` | Returns token metadata |
| `get-contract-owner` | — | `principal` | Returns contract owner |
| `is-vehicle-active` | vehicle-id | `bool` | Returns vehicle active status |

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u101 | `ERR-NOT-AUTHORIZED` | Caller lacks permission |
| u102 | `ERR-VEHICLE-NOT-FOUND` | Vehicle ID doesn't exist or inactive |
| u103 | `ERR-MARKETPLACE-FROZEN` | Marketplace is frozen |
| u104 | `ERR-INSUFFICIENT-BALANCE` | Sender lacks sufficient shares |
| u105 | `ERR-INVALID-AMOUNT` | Transfer amount is zero |
| u106 | `ERR-SELF-TRANSFER` | Cannot transfer to self |
| u107 | `ERR-VEHICLE-EXISTS` | VIN already registered |
| u108 | `ERR-INVALID-VIN` | VIN is not 17 characters |
| u109 | `ERR-ZERO-SHARES` | Cannot create vehicle with zero shares |

## Events

The contract emits events via `print` for off-chain indexing:

```clarity
;; Vehicle listed
{event: "list-vehicle", vehicle-id: uint, vin: string, manager: principal, ...}

;; Shares transferred
{event: "transfer-shares", vehicle-id: uint, sender: principal, recipient: principal, amount: uint}

;; Manager updated
{event: "update-manager", vehicle-id: uint, new-manager: principal}

;; Vehicle deactivated
{event: "deactivate-vehicle", vehicle-id: uint}
```

## Security Considerations

1. **Access Control**: Only the contract owner can list vehicles and perform administrative actions
2. **Input Validation**: VIN length and share amounts are validated
3. **Duplicate Prevention**: VINs cannot be reused across vehicles
4. **Balance Checks**: Transfers verify sufficient balance before execution
5. **Self-Transfer Prevention**: Users cannot transfer shares to themselves

## Testing

Create test files in the `tests/` directory:

```typescript
// tests/auto-share-marketplace_test.ts
import { Clarinet, Tx, Chain, Account, types } from 'https://deno.land/x/clarinet/index.ts';

Clarinet.test({
  name: "Can list a new vehicle",
  async fn(chain: Chain, accounts: Map<string, Account>) {
    const deployer = accounts.get('deployer')!;
    const manager = accounts.get('wallet_1')!;

    let block = chain.mineBlock([
      Tx.contractCall('auto-share-marketplace', 'list-new-vehicle', [
        types.ascii("1HGBH41JXMN109186"),
        types.principal(manager.address),
        types.uint(1000000),
        types.ascii("Test Vehicle"),
        types.ascii("TEST"),
        types.ascii("https://example.com/meta")
      ], deployer.address)
    ]);

    block.receipts[0].result.expectOk().expectUint(1);
  }
});
```

Run tests:
```bash
clarinet test
```

## License

MIT License

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Run `clarinet check` and `clarinet test`
5. Submit a pull request

## Disclaimer

This smart contract is provided as-is. Users should conduct their own security audits before deploying to mainnet. Fractional vehicle ownership may be subject to securities regulations in various jurisdictions.