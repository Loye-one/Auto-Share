;; ---------------------------------------------------------
;; Contract: auto-share-marketplace.clar
;; Description: Manages fractional ownership of high-value
;; vehicles. Each vehicle listed on the platform has its own
;; fungible token representing ownership shares.
;;
;; Version: 1.0.0
;; ---------------------------------------------------------

;; --- Trait Definitions ---
(define-trait ft-trait
  ((transfer (uint principal principal) (response bool uint))
   (get-name () (response (string-ascii 32) uint))
   (get-symbol () (response (string-ascii 10) uint))
   (get-decimals () (response uint uint))
   (get-balance (principal) (response uint uint))
   (get-total-supply () (response uint uint))
   (get-token-uri () (response (optional (string-ascii 256)) uint))))

;; --- Constants and Errors ---
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u101))
(define-constant ERR-VEHICLE-NOT-FOUND (err u102))
(define-constant ERR-MARKETPLACE-FROZEN (err u103))

;; --- Data Storage ---
(define-data-var last-vehicle-id uint u0)
(define-data-var marketplace-frozen bool false)

;; --- Data Maps ---
;; Maps a vehicle ID to its fungible token contract principal.
(define-map vehicle-id-to-ft-contract uint principal)
;; Maps vehicle ID to key details.
(define-map vehicle-details uint {
  vin: (string-ascii 17),
  manager: principal,
  total-shares: uint
})

;; =========================================================
;; --- Administrative Functions ---
;; =========================================================

;; @desc Freezes the marketplace, preventing new vehicles from being listed.
;; @param freeze: Boolean to set the frozen status.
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

;; @desc Lists a new vehicle for fractional ownership. Deploys a new FT contract for it.
;;       Can only be called by the contract owner (marketplace operator).
;; @param vin: The VIN of the vehicle.
;; @param manager: The principal responsible for managing the physical asset.
;; @param total-shares: The total number of shares (tokens) to be created.
;; @param ft-name: The name for the new fungible token.
;; @param ft-symbol: The symbol for the new fungible token.
;; @param ft-metadata-uri: Metadata URI for the token.
;; @returns (response principal uint) The principal of the newly deployed FT contract.
(define-public (list-new-vehicle (vin (string-ascii 17)) (manager principal) (total-shares uint) (ft-name (string-ascii 32)) (ft-symbol (string-ascii 10)) (ft-metadata-uri (string-ascii 256)))
  (begin
    (asserts! (not (var-get marketplace-frozen)) ERR-MARKETPLACE-FROZEN)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    (let ((vehicle-id (+ u1 (var-get last-vehicle-id))))
      ;; Deploy a new contract for the vehicle's shares
      (let ((ft-contract (try! (contract-deploy?
            (define-fungible-token vehicle-shares total-shares)
            (define-data-var token-name (string-ascii 32) ft-name)
            (define-data-var token-symbol (string-ascii 10) ft-symbol)
            (define-data-var token-uri (string-ascii 256) ft-metadata-uri)
            (define-constant MINT_RECIPIENT manager)

            (define-public (transfer (amount uint) (sender principal) (recipient principal))
              (begin
                (asserts! (is-eq tx-sender sender) (err u1))
                (ft-transfer? vehicle-shares amount sender recipient)
              )
            )
            (define-read-only (get-name) (ok (var-get token-name)))
            (define-read-only (get-symbol) (ok (var-get token-symbol)))
            (define-read-only (get-decimals) (ok u0))
            (define-read-only (get-balance (who principal)) (ok (ft-get-balance vehicle-shares who)))
            (define-read-only (get-total-supply) (ok (ft-get-total-supply vehicle-shares)))
            (define-read-only (get-token-uri) (ok (var-get token-uri)))
            (begin (ft-mint? vehicle-shares total-shares MINT_RECIPIENT) (ok true))
          ))))
        (map-set vehicle-id-to-ft-contract vehicle-id ft-contract)
        (map-set vehicle-details vehicle-id {
          vin: vin,
          manager: manager,
          total-shares: total-shares
        })
        (var-set last-vehicle-id vehicle-id)

        (print {
          event: "list-vehicle",
          vehicle-id: vehicle-id,
          ft-contract: ft-contract,
          manager: manager
        })
        (ok ft-contract)
      )
    )
  )
)

;; @desc A wrapper function to facilitate share transfers through this main contract.
;; @param vehicle-id: The ID of the vehicle whose shares are being transferred.
;; @param amount: The number of shares to transfer.
;; @param recipient: The principal receiving the shares.
;; @returns (response bool uint)
(define-public (transfer-shares (vehicle-id uint) (amount uint) (recipient principal))
  (begin
    (let ((ft-contract (unwrap! (map-get? vehicle-id-to-ft-contract vehicle-id) ERR-VEHICLE-NOT-FOUND)))
      (contract-call? .auto-share-marketplace-ft-trait.transfer amount tx-sender recipient)
    )
  )
)

;; =========================================================
;; --- Read-Only Functions ---
;; =========================================================

;; @desc Gets the details for a specific listed vehicle.
;; @param vehicle-id: The ID of the vehicle.
;; @returns (optional {vin: (string-ascii 17), ...})
(define-read-only (get-vehicle-details (vehicle-id uint))
  (map-get? vehicle-details vehicle-id)
)

;; @desc Gets the fungible token contract principal for a given vehicle ID.
;; @param vehicle-id: The ID of the vehicle.
;; @returns (optional principal)
(define-read-only (get-vehicle-ft-contract (vehicle-id uint))
  (map-get? vehicle-id-to-ft-contract vehicle-id)
)

;; @desc Gets the share balance of a user for a specific vehicle.
;; @param vehicle-id: The ID of the vehicle.
;; @param owner: The principal of the user.
;; @returns (response uint uint)
(define-read-only (get-user-balance (vehicle-id uint) (owner principal))
  (let ((ft-contract (unwrap! (map-get? vehicle-id-to-ft-contract vehicle-id) ERR-VEHICLE-NOT-FOUND)))
    (contract-call? .auto-share-marketplace-ft-trait.get-balance owner)
  )
)

;; @desc Gets the total number of shares for a vehicle.
;; @param vehicle-id: The ID of the vehicle.
;; @returns (response uint uint)
(define-read-only (get-total-vehicle-shares (vehicle-id uint))
  (let ((ft-contract (unwrap! (map-get? vehicle-id-to-ft-contract vehicle-id) ERR-VEHICLE-NOT-FOUND)))
    (contract-call? .auto-share-marketplace-ft-trait.get-total-supply)
  )
)

;; @desc Gets the last vehicle ID that was created.
;; @returns uint
(define-read-only (get-last-vehicle-id)
  (var-get last-vehicle-id)
)