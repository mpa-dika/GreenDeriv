;; title: GreenDeriv
;; version: 1.0.0
;; summary: Complex derivative instruments based on carbon credit price movements
;; description: This contract enables creating, trading, and settling derivative positions
;;              tied to carbon credit prices. Users can create long/short positions,
;;              provide collateral, and settle based on oracle price feeds.

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-POSITION (err u101))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u102))
(define-constant ERR-POSITION-NOT-FOUND (err u103))
(define-constant ERR-POSITION-EXPIRED (err u104))
(define-constant ERR-POSITION-NOT-EXPIRED (err u105))
(define-constant ERR-INVALID-PRICE (err u106))
(define-constant ERR-ALREADY-SETTLED (err u107))
(define-constant ERR-INVALID-LEVERAGE (err u108))
(define-constant ERR-TRANSFER-FAILED (err u109))

;; Minimum collateral ratio (150%)
(define-constant MIN-COLLATERAL-RATIO u150)
;; Maximum leverage (10x)
(define-constant MAX-LEVERAGE u10)
;; Basis points for calculations (100%)
(define-constant BASIS-POINTS u10000)

;; data vars
(define-data-var position-nonce uint u0)
(define-data-var current-carbon-price uint u1000000) ;; Price in micro-units (1 STX = 1,000,000 micro-STX)
(define-data-var last-price-update uint u0)
(define-data-var price-oracle principal CONTRACT-OWNER)

;; data maps
;; Position details for each derivative
(define-map positions
  { position-id: uint }
  {
    owner: principal,
    position-type: (string-ascii 10), ;; "LONG" or "SHORT"
    strike-price: uint,
    size: uint,
    collateral: uint,
    leverage: uint,
    entry-price: uint,
    expiry-block: uint,
    is-settled: bool,
    settlement-value: uint
  }
)

;; Track user positions
(define-map user-positions
  { user: principal }
  { position-ids: (list 100 uint) }
)

;; Total value locked in the contract
(define-data-var total-value-locked uint u0)

;; read only functions

;; Get current carbon credit price
(define-read-only (get-carbon-price)
  (ok (var-get current-carbon-price))
)

;; Get position details
(define-read-only (get-position (position-id uint))
  (ok (map-get? positions { position-id: position-id }))
)

;; Get all positions for a user
(define-read-only (get-user-positions (user principal))
  (ok (default-to { position-ids: (list) }
      (map-get? user-positions { user: user })))
)

;; Get total value locked
(define-read-only (get-tvl)
  (ok (var-get total-value-locked))
)

;; Calculate position value based on current price
(define-read-only (calculate-position-value (position-id uint))
  (let (
    (position (unwrap! (map-get? positions { position-id: position-id }) ERR-POSITION-NOT-FOUND))
    (current-price (var-get current-carbon-price))
    (entry-price (get entry-price position))
    (size (get size position))
    (position-type (get position-type position))
    (leverage (get leverage position))
  )
    (if (is-eq position-type "LONG")
      ;; For LONG: profit = (current-price - entry-price) * size * leverage / BASIS-POINTS
      (let ((price-diff (if (> current-price entry-price)
                           (- current-price entry-price)
                           u0)))
        (ok (/ (* (* price-diff size) leverage) BASIS-POINTS)))
      ;; For SHORT: profit = (entry-price - current-price) * size * leverage / BASIS-POINTS
      (let ((price-diff (if (> entry-price current-price)
                           (- entry-price current-price)
                           u0)))
        (ok (/ (* (* price-diff size) leverage) BASIS-POINTS)))
    )
  )
)

;; Check if position is liquidatable (collateral below minimum ratio)
(define-read-only (is-liquidatable (position-id uint))
  (let (
    (position (unwrap! (map-get? positions { position-id: position-id }) ERR-POSITION-NOT-FOUND))
    (position-value (unwrap! (calculate-position-value position-id) ERR-INVALID-POSITION))
    (collateral (get collateral position))
    (current-price (var-get current-carbon-price))
    (entry-price (get entry-price position))
    (position-type (get position-type position))
  )
    ;; Calculate loss
    (let (
      (loss (if (is-eq position-type "LONG")
               (if (> entry-price current-price)
                   (- entry-price current-price)
                   u0)
               (if (> current-price entry-price)
                   (- current-price entry-price)
                   u0)))
      (adjusted-loss (/ (* loss (get size position)) BASIS-POINTS))
    )
      ;; If loss exceeds collateral threshold, it's liquidatable
      (ok (> (* adjusted-loss u100) (* collateral MIN-COLLATERAL-RATIO)))
    )
  )
)

;; public functions

;; Update carbon price (only oracle can call)
(define-public (update-carbon-price (new-price uint))
  (begin
    (asserts! (is-eq tx-sender (var-get price-oracle)) ERR-NOT-AUTHORIZED)
    (asserts! (> new-price u0) ERR-INVALID-PRICE)
    (var-set current-carbon-price new-price)
    (var-set last-price-update stacks-block-height)
    (ok new-price)
  )
)

;; Set price oracle (only contract owner)
(define-public (set-price-oracle (new-oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set price-oracle new-oracle)
    (ok true)
  )
)

;; Create a new derivative position
(define-public (create-position
    (position-type (string-ascii 10))
    (size uint)
    (leverage uint)
    (expiry-blocks uint))
  (let (
    (position-id (+ (var-get position-nonce) u1))
    (current-price (var-get current-carbon-price))
    (required-collateral (/ (* size current-price) (* leverage u100)))
  )
    ;; Validations
    (asserts! (or (is-eq position-type "LONG") (is-eq position-type "SHORT")) ERR-INVALID-POSITION)
    (asserts! (> size u0) ERR-INVALID-POSITION)
    (asserts! (and (> leverage u0) (<= leverage MAX-LEVERAGE)) ERR-INVALID-LEVERAGE)
    (asserts! (> expiry-blocks u0) ERR-INVALID-POSITION)

    ;; Transfer collateral from user
    (unwrap! (stx-transfer? required-collateral tx-sender (as-contract tx-sender)) ERR-TRANSFER-FAILED)

    ;; Create position
    (map-set positions
      { position-id: position-id }
      {
        owner: tx-sender,
        position-type: position-type,
        strike-price: current-price,
        size: size,
        collateral: required-collateral,
        leverage: leverage,
        entry-price: current-price,
        expiry-block: (+ stacks-block-height expiry-blocks),
        is-settled: false,
        settlement-value: u0
      }
    )

    ;; Update user positions
    (let ((user-pos (default-to { position-ids: (list) }
                     (map-get? user-positions { user: tx-sender }))))
      (map-set user-positions
        { user: tx-sender }
        { position-ids: (unwrap! (as-max-len? (append (get position-ids user-pos) position-id) u100) ERR-INVALID-POSITION) }
      )
    )

    ;; Update TVL
    (var-set total-value-locked (+ (var-get total-value-locked) required-collateral))
    (var-set position-nonce position-id)

    (ok position-id)
  )
)

;; Settle a position (can be called by owner after expiry)
(define-public (settle-position (position-id uint))
  (let (
    (position (unwrap! (map-get? positions { position-id: position-id }) ERR-POSITION-NOT-FOUND))
    (current-price (var-get current-carbon-price))
  )
    ;; Validations
    (asserts! (is-eq tx-sender (get owner position)) ERR-NOT-AUTHORIZED)
    (asserts! (>= stacks-block-height (get expiry-block position)) ERR-POSITION-NOT-EXPIRED)
    (asserts! (not (get is-settled position)) ERR-ALREADY-SETTLED)

    ;; Calculate settlement value
    (let (
      (entry-price (get entry-price position))
      (size (get size position))
      (collateral (get collateral position))
      (leverage (get leverage position))
      (position-type (get position-type position))
      (price-diff (if (is-eq position-type "LONG")
                     (if (> current-price entry-price)
                         (- current-price entry-price)
                         (- u0 (- entry-price current-price)))
                     (if (> entry-price current-price)
                         (- entry-price current-price)
                         (- u0 (- current-price entry-price)))))
      (pnl (/ (* (* price-diff size) leverage) BASIS-POINTS))
      (settlement-amount (if (> pnl u0)
                            (+ collateral pnl)
                            (if (> collateral pnl)
                                (- collateral pnl)
                                u0)))
    )
      ;; Update position as settled
      (map-set positions
        { position-id: position-id }
        (merge position {
          is-settled: true,
          settlement-value: settlement-amount
        })
      )

      ;; Transfer settlement amount to user
      (if (> settlement-amount u0)
        (begin
          (unwrap! (as-contract (stx-transfer? settlement-amount tx-sender (get owner position))) ERR-TRANSFER-FAILED)
          (var-set total-value-locked (- (var-get total-value-locked) collateral))
          (ok settlement-amount)
        )
        (begin
          (var-set total-value-locked (- (var-get total-value-locked) collateral))
          (ok u0)
        )
      )
    )
  )
)

;; Liquidate an undercollateralized position
(define-public (liquidate-position (position-id uint))
  (let (
    (position (unwrap! (map-get? positions { position-id: position-id }) ERR-POSITION-NOT-FOUND))
    (liquidatable (unwrap! (is-liquidatable position-id) ERR-INVALID-POSITION))
  )
    ;; Validations
    (asserts! liquidatable ERR-INSUFFICIENT-COLLATERAL)
    (asserts! (not (get is-settled position)) ERR-ALREADY-SETTLED)

    ;; Mark position as settled with 0 value
    (map-set positions
      { position-id: position-id }
      (merge position {
        is-settled: true,
        settlement-value: u0
      })
    )

    ;; Update TVL
    (var-set total-value-locked (- (var-get total-value-locked) (get collateral position)))

    ;; Liquidator gets a portion of collateral (5%)
    (let ((liquidation-reward (/ (get collateral position) u20)))
      (unwrap! (as-contract (stx-transfer? liquidation-reward tx-sender tx-sender)) ERR-TRANSFER-FAILED)
      (ok liquidation-reward)
    )
  )
)

;; Close position early (before expiry)
(define-public (close-position (position-id uint))
  (let (
    (position (unwrap! (map-get? positions { position-id: position-id }) ERR-POSITION-NOT-FOUND))
  )
    ;; Validations
    (asserts! (is-eq tx-sender (get owner position)) ERR-NOT-AUTHORIZED)
    (asserts! (not (get is-settled position)) ERR-ALREADY-SETTLED)

    ;; Calculate current value and settle
    (let (
      (position-value (unwrap! (calculate-position-value position-id) ERR-INVALID-POSITION))
      (collateral (get collateral position))
      (settlement-amount (+ collateral position-value))
    )
      ;; Update position as settled
      (map-set positions
        { position-id: position-id }
        (merge position {
          is-settled: true,
          settlement-value: settlement-amount
        })
      )

      ;; Transfer settlement amount to user
      (unwrap! (as-contract (stx-transfer? settlement-amount tx-sender (get owner position))) ERR-TRANSFER-FAILED)
      (var-set total-value-locked (- (var-get total-value-locked) collateral))
      (ok settlement-amount)
    )
  )
)
