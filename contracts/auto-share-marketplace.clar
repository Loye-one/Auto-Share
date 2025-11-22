;; ---------------------------------------------------------
;; Contract: auto-share-marketplace.clar
;; Description: Manages fractional ownership of high-value
;; vehicles. Uses internal accounting to track shares per
;; vehicle rather than deploying separate FT contracts.
;;
;; Version: 2.0.0 (Refactored for Clarity compatibility)
;; ---------------------------------------------------------

;; --- Constants and Errors ---
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u101))
(define-constant ERR-VEHICLE-NOT-FOUND (err u102))
(define-constant ERR-MARKETPLACE-FROZEN (err u103))
(define-constant ERR-INSUFFICIENT-BALANCE (err u104))
(define-constant ERR-INVALID-AMOUNT (err u105))
(define-constant ERR-SELF-TRANSFER (err u106))
(define-constant ERR-VEHICLE-EXISTS (err u107))
(define-constant ERR-INVALID-VIN (err u108))
(define-constant ERR-ZERO-SHARES (err u109))

;; --- Data Storage ---
(define-data-var last-vehicle-id uint u0)
(define-data-var marketplace-frozen bool false)

;; --- Data Maps ---

;; Maps vehicle ID to its details
(define-map vehicle-details uint {
  vin: (string-ascii 17),
  manager: principal,
  total-shares: uint,
  token-name: (string-ascii 32),
  token-symbol: (string-ascii 10),
  token-uri: (string-ascii 256),
  is-active: bool
})

;; Maps (vehicle-id, owner) to share balance
(define-map share-balances {vehicle-id: uint, owner: principal} uint)

;; Maps VIN to vehicle-id (to prevent duplicate VINs)
(define-map vin-to-vehicle-id (string-ascii 17) uint)

;; =========================================================
;; --- Administrative Functions ---
;; =========================================================

;; @desc Freezes the marketplace, preventing new vehicles from being listed
;; @param freeze: Boolean to set the frozen status
;; @returns (response bool uint)
(define-public (set-marketplace-frozen (freeze bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (var-set marketplace-frozen freeze))
  )
)

;; =========================================================
;; --- Core Functions ---
;; =========================================================

;; @desc Lists a new vehicle for fractional ownership
;; @param vin: The VIN of the vehicle (must be exactly 17 characters)
;; @param manager: The principal responsible for managing the physical asset
;; @param total-shares: The total number of shares to be created
;; @param ft-name: The name for the vehicle's shares
;; @param ft-symbol: The symbol for the vehicle's shares
;; @param ft-metadata-uri: Metadata URI for the token
;; @returns (response uint uint) The ID of the newly listed vehicle
(define-public (list-new-vehicle 
    (vin (string-ascii 17)) 
    (manager principal) 
    (total-shares uint) 
    (ft-name (string-ascii 32)) 
    (ft-symbol (string-ascii 10)) 
    (ft-metadata-uri (string-ascii 256)))
  (let 
    (
      (vehicle-id (+ u1 (var-get last-vehicle-id)))
    )
    ;; Validate inputs
    (asserts! (not (var-get marketplace-frozen)) ERR-MARKETPLACE-FROZEN)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> total-shares u0) ERR-ZERO-SHARES)
    (asserts! (is-eq (len vin) u17) ERR-INVALID-VIN)
    (asserts! (is-none (map-get? vin-to-vehicle-id vin)) ERR-VEHICLE-EXISTS)

    ;; Store vehicle details
    (map-set vehicle-details vehicle-id {
      vin: vin,
      manager: manager,
      total-shares: total-shares,
      token-name: ft-name,
      token-symbol: ft-symbol,
      token-uri: ft-metadata-uri,
      is-active: true
    })

    ;; Map VIN to vehicle ID
    (map-set vin-to-vehicle-id vin vehicle-id)

    ;; Mint all shares to the manager
    (map-set share-balances {vehicle-id: vehicle-id, owner: manager} total-shares)

    ;; Update last vehicle ID
    (var-set last-vehicle-id vehicle-id)

    ;; Emit event
    (print {
      event: "list-vehicle",
      vehicle-id: vehicle-id,
      vin: vin,
      manager: manager,
      total-shares: total-shares,
      token-name: ft-name,
      token-symbol: ft-symbol
    })

    (ok vehicle-id)
  )
)

;; @desc Transfers shares of a vehicle from sender to recipient
;; @param vehicle-id: The ID of the vehicle whose shares are being transferred
;; @param amount: The number of shares to transfer
;; @param recipient: The principal receiving the shares
;; @returns (response bool uint)
(define-public (transfer-shares (vehicle-id uint) (amount uint) (recipient principal))
  (let
    (
      (sender tx-sender)
      (sender-balance (default-to u0 (map-get? share-balances {vehicle-id: vehicle-id, owner: sender})))
      (recipient-balance (default-to u0 (map-get? share-balances {vehicle-id: vehicle-id, owner: recipient})))
      (vehicle (unwrap! (map-get? vehicle-details vehicle-id) ERR-VEHICLE-NOT-FOUND))
    )
    ;; Validate transfer
    (asserts! (get is-active vehicle) ERR-VEHICLE-NOT-FOUND)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (not (is-eq sender recipient)) ERR-SELF-TRANSFER)
    (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)

    ;; Update balances
    (map-set share-balances {vehicle-id: vehicle-id, owner: sender} (- sender-balance amount))
    (map-set share-balances {vehicle-id: vehicle-id, owner: recipient} (+ recipient-balance amount))

    ;; Emit transfer event
    (print {
      event: "transfer-shares",
      vehicle-id: vehicle-id,
      sender: sender,
      recipient: recipient,
      amount: amount
    })

    (ok true)
  )
)

;; @desc Allows the contract owner to update a vehicle's manager
;; @param vehicle-id: The ID of the vehicle
;; @param new-manager: The new manager principal
;; @returns (response bool uint)
(define-public (update-vehicle-manager (vehicle-id uint) (new-manager principal))
  (let
    (
      (vehicle (unwrap! (map-get? vehicle-details vehicle-id) ERR-VEHICLE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (map-set vehicle-details vehicle-id (merge vehicle {manager: new-manager}))

    (print {
      event: "update-manager",
      vehicle-id: vehicle-id,
      new-manager: new-manager
    })

    (ok true)
  )
)

;; @desc Deactivates a vehicle listing (soft delete)
;; @param vehicle-id: The ID of the vehicle to deactivate
;; @returns (response bool uint)
(define-public (deactivate-vehicle (vehicle-id uint))
  (let
    (
      (vehicle (unwrap! (map-get? vehicle-details vehicle-id) ERR-VEHICLE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (map-set vehicle-details vehicle-id (merge vehicle {is-active: false}))

    (print {
      event: "deactivate-vehicle",
      vehicle-id: vehicle-id
    })

    (ok true)
  )
)

;; =========================================================
;; --- Read-Only Functions ---
;; =========================================================

;; @desc Gets the details for a specific listed vehicle
;; @param vehicle-id: The ID of the vehicle
;; @returns (optional {...})
(define-read-only (get-vehicle-details (vehicle-id uint))
  (map-get? vehicle-details vehicle-id)
)

;; @desc Gets the share balance of a user for a specific vehicle
;; @param vehicle-id: The ID of the vehicle
;; @param owner: The principal of the user
;; @returns uint
(define-read-only (get-user-balance (vehicle-id uint) (owner principal))
  (default-to u0 (map-get? share-balances {vehicle-id: vehicle-id, owner: owner}))
)

;; @desc Gets the total number of shares for a vehicle
;; @param vehicle-id: The ID of the vehicle
;; @returns (optional uint)
(define-read-only (get-total-vehicle-shares (vehicle-id uint))
  (match (map-get? vehicle-details vehicle-id)
    vehicle (some (get total-shares vehicle))
    none
  )
)

;; @desc Gets the last vehicle ID that was created
;; @returns uint
(define-read-only (get-last-vehicle-id)
  (var-get last-vehicle-id)
)

;; @desc Gets the vehicle ID by VIN
;; @param vin: The VIN to look up
;; @returns (optional uint)
(define-read-only (get-vehicle-id-by-vin (vin (string-ascii 17)))
  (map-get? vin-to-vehicle-id vin)
)

;; @desc Checks if the marketplace is frozen
;; @returns bool
(define-read-only (is-marketplace-frozen)
  (var-get marketplace-frozen)
)

;; @desc Gets token metadata for a vehicle
;; @param vehicle-id: The ID of the vehicle
;; @returns (optional {...})
(define-read-only (get-token-metadata (vehicle-id uint))
  (match (map-get? vehicle-details vehicle-id)
    vehicle (some {
      name: (get token-name vehicle),
      symbol: (get token-symbol vehicle),
      uri: (get token-uri vehicle),
      decimals: u0
    })
    none
  )
)

;; @desc Gets the contract owner
;; @returns principal
(define-read-only (get-contract-owner)
  CONTRACT-OWNER
)

;; @desc Checks if a vehicle is active
;; @param vehicle-id: The ID of the vehicle
;; @returns bool
(define-read-only (is-vehicle-active (vehicle-id uint))
  (match (map-get? vehicle-details vehicle-id)
    vehicle (get is-active vehicle)
    false
  )
)