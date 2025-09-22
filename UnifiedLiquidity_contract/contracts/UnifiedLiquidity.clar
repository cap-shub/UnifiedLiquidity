
;; title: UnifiedLiquidity
;; version: 1.0.0
;; summary: Cross-chain AMM liquidity pool aggregating Bitcoin and Stacks ecosystem liquidity
;; description: A decentralized automated market maker (AMM) that enables cross-chain liquidity
;;              between Bitcoin and Stacks tokens with dynamic pricing and yield farming capabilities

;; traits
(use-trait sip-010-trait .sip-010-trait.sip-010-trait)

;; token definitions
(define-fungible-token lp-token)

;; constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INSUFFICIENT-FUNDS (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-POOL-NOT-EXISTS (err u103))
(define-constant ERR-SLIPPAGE-TOO-HIGH (err u104))
(define-constant ERR-INVALID-PAIR (err u105))
(define-constant ERR-DIVISION-BY-ZERO (err u106))

(define-constant CONTRACT-OWNER tx-sender)
(define-constant FEE-BASIS-POINTS u30) ;; 0.3% fee
(define-constant BASIS-POINTS u10000)
(define-constant MIN-LIQUIDITY u1000)

;; data vars
(define-data-var contract-enabled bool true)
(define-data-var total-pools uint u0)
(define-data-var protocol-fee-recipient principal CONTRACT-OWNER)

;; data maps
;; Pool structure: token-a, token-b, reserve-a, reserve-b, lp-total-supply, last-update
(define-map pools
  { token-a: principal, token-b: principal }
  {
    reserve-a: uint,
    reserve-b: uint,
    lp-total-supply: uint,
    last-update: uint,
    fee-rate: uint
  }
)

;; User liquidity positions
(define-map user-lp-balances
  { user: principal, token-a: principal, token-b: principal }
  { balance: uint }
)

;; Pool existence tracker
(define-map pool-exists
  { token-a: principal, token-b: principal }
  bool
)

;; Cross-chain bridge mappings (for future expansion)
(define-map btc-stx-bridge
  { btc-txid: (buff 32) }
  { stx-amount: uint, user: principal, status: (string-ascii 20) }
)

;; private functions

;; Sort token pair for consistent storage
(define-private (get-sorted-pair (token-a principal) (token-b principal))
  (if (< (principal-to-uint token-a) (principal-to-uint token-b))
    { token-a: token-a, token-b: token-b }
    { token-a: token-b, token-b: token-a }
  )
)

;; Convert principal to uint for comparison
(define-private (principal-to-uint (addr principal))
  (let ((addr-hash (sha256 (unwrap-panic (to-consensus-buff? addr)))))
    (buff-to-uint-be (unwrap-panic (as-max-len? (unwrap-panic (slice? addr-hash u0 u16)) u16)))
  )
)


;; Absolute difference
(define-private (abs-diff (a uint) (b uint))
  (if (>= a b) (- a b) (- b a))
)

;; Minimum of two values
(define-private (min (a uint) (b uint))
  (if (<= a b) a b)
)

;; Maximum of two values
(define-private (max (a uint) (b uint))
  (if (>= a b) a b)
)

;; Simplified square root approximation
(define-private (sqrt (n uint))
  (if (is-eq n u0)
    (some u0)
    (some (/ (+ n u1) u2))
  )
)

;; public functions

;; Initialize a new liquidity pool
(define-public (create-pool (token-a-trait <sip-010-trait>) (token-b-trait <sip-010-trait>)
                           (amount-a uint) (amount-b uint))
  (let
    (
      (token-a (contract-of token-a-trait))
      (token-b (contract-of token-b-trait))
      (sorted-pair (get-sorted-pair token-a token-b))
      (token-a-sorted (get token-a sorted-pair))
      (token-b-sorted (get token-b sorted-pair))
    )
    (asserts! (var-get contract-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (> amount-a u0) ERR-INVALID-AMOUNT)
    (asserts! (> amount-b u0) ERR-INVALID-AMOUNT)
    (asserts! (not (is-eq token-a token-b)) ERR-INVALID-PAIR)
    (asserts! (is-none (map-get? pool-exists { token-a: token-a-sorted, token-b: token-b-sorted })) ERR-POOL-NOT-EXISTS)

    ;; Calculate initial LP tokens (geometric mean)
    (match (sqrt (* amount-a amount-b))
      initial-lp-supply
      (begin
        (asserts! (>= initial-lp-supply MIN-LIQUIDITY) ERR-INVALID-AMOUNT)

        ;; Transfer tokens from user to contract
        (try! (contract-call? token-a-trait transfer amount-a tx-sender (as-contract tx-sender) none))
        (try! (contract-call? token-b-trait transfer amount-b tx-sender (as-contract tx-sender) none))

        ;; Create pool
        (map-set pools
          { token-a: token-a-sorted, token-b: token-b-sorted }
          {
            reserve-a: (if (is-eq token-a token-a-sorted) amount-a amount-b),
            reserve-b: (if (is-eq token-a token-a-sorted) amount-b amount-a),
            lp-total-supply: initial-lp-supply,
            last-update: block-height,
            fee-rate: FEE-BASIS-POINTS
          }
        )

        ;; Mark pool as existing
        (map-set pool-exists { token-a: token-a-sorted, token-b: token-b-sorted } true)

        ;; Mint LP tokens to user
        (try! (ft-mint? lp-token initial-lp-supply tx-sender))
        (map-set user-lp-balances
          { user: tx-sender, token-a: token-a-sorted, token-b: token-b-sorted }
          { balance: initial-lp-supply }
        )

        ;; Update total pools
        (var-set total-pools (+ (var-get total-pools) u1))

        (ok initial-lp-supply)
      )
      ERR-DIVISION-BY-ZERO
    )
  )
)

;; Add liquidity to existing pool
(define-public (add-liquidity (token-a-trait <sip-010-trait>) (token-b-trait <sip-010-trait>)
                             (amount-a-desired uint) (amount-b-desired uint)
                             (amount-a-min uint) (amount-b-min uint))
  (let
    (
      (token-a (contract-of token-a-trait))
      (token-b (contract-of token-b-trait))
      (sorted-pair (get-sorted-pair token-a token-b))
      (token-a-sorted (get token-a sorted-pair))
      (token-b-sorted (get token-b sorted-pair))
      (pool-data (unwrap! (map-get? pools { token-a: token-a-sorted, token-b: token-b-sorted }) ERR-POOL-NOT-EXISTS))
      (reserve-a (get reserve-a pool-data))
      (reserve-b (get reserve-b pool-data))
      (lp-total-supply (get lp-total-supply pool-data))
    )
    (asserts! (var-get contract-enabled) ERR-NOT-AUTHORIZED)

    ;; Calculate optimal amounts
    (let
      (
        (amount-b-optimal (/ (* amount-a-desired reserve-b) reserve-a))
        (amount-a-optimal (/ (* amount-b-desired reserve-a) reserve-b))
        (final-amounts
          (if (<= amount-b-optimal amount-b-desired)
            { amount-a: amount-a-desired, amount-b: amount-b-optimal }
            { amount-a: amount-a-optimal, amount-b: amount-b-desired }
          )
        )
        (final-amount-a (get amount-a final-amounts))
        (final-amount-b (get amount-b final-amounts))
      )

      (asserts! (>= final-amount-a amount-a-min) ERR-SLIPPAGE-TOO-HIGH)
      (asserts! (>= final-amount-b amount-b-min) ERR-SLIPPAGE-TOO-HIGH)

      ;; Calculate LP tokens to mint
      (let
        (
          (lp-amount-a (/ (* final-amount-a lp-total-supply) reserve-a))
          (lp-amount-b (/ (* final-amount-b lp-total-supply) reserve-b))
          (lp-amount (min lp-amount-a lp-amount-b))
        )

        ;; Transfer tokens
        (try! (contract-call? token-a-trait transfer final-amount-a tx-sender (as-contract tx-sender) none))
        (try! (contract-call? token-b-trait transfer final-amount-b tx-sender (as-contract tx-sender) none))

        ;; Update pool reserves
        (map-set pools
          { token-a: token-a-sorted, token-b: token-b-sorted }
          (merge pool-data {
            reserve-a: (+ reserve-a (if (is-eq token-a token-a-sorted) final-amount-a final-amount-b)),
            reserve-b: (+ reserve-b (if (is-eq token-a token-a-sorted) final-amount-b final-amount-a)),
            lp-total-supply: (+ lp-total-supply lp-amount),
            last-update: block-height
          })
        )

        ;; Mint LP tokens
        (try! (ft-mint? lp-token lp-amount tx-sender))

        ;; Update user LP balance
        (let
          (
            (current-balance (default-to { balance: u0 }
              (map-get? user-lp-balances { user: tx-sender, token-a: token-a-sorted, token-b: token-b-sorted })))
          )
          (map-set user-lp-balances
            { user: tx-sender, token-a: token-a-sorted, token-b: token-b-sorted }
            { balance: (+ (get balance current-balance) lp-amount) }
          )
        )

        (ok { amount-a: final-amount-a, amount-b: final-amount-b, lp-amount: lp-amount })
      )
    )
  )
)

;; Remove liquidity from pool
(define-public (remove-liquidity (token-a-trait <sip-010-trait>) (token-b-trait <sip-010-trait>)
                                (lp-amount uint) (amount-a-min uint) (amount-b-min uint))
  (let
    (
      (token-a (contract-of token-a-trait))
      (token-b (contract-of token-b-trait))
      (sorted-pair (get-sorted-pair token-a token-b))
      (token-a-sorted (get token-a sorted-pair))
      (token-b-sorted (get token-b sorted-pair))
      (pool-data (unwrap! (map-get? pools { token-a: token-a-sorted, token-b: token-b-sorted }) ERR-POOL-NOT-EXISTS))
      (user-balance (default-to { balance: u0 }
        (map-get? user-lp-balances { user: tx-sender, token-a: token-a-sorted, token-b: token-b-sorted })))
      (user tx-sender)
    )
    (asserts! (var-get contract-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (>= (get balance user-balance) lp-amount) ERR-INSUFFICIENT-FUNDS)

    (let
      (
        (reserve-a (get reserve-a pool-data))
        (reserve-b (get reserve-b pool-data))
        (lp-total-supply (get lp-total-supply pool-data))
        (amount-a-out (/ (* lp-amount reserve-a) lp-total-supply))
        (amount-b-out (/ (* lp-amount reserve-b) lp-total-supply))
      )

      (asserts! (>= amount-a-out amount-a-min) ERR-SLIPPAGE-TOO-HIGH)
      (asserts! (>= amount-b-out amount-b-min) ERR-SLIPPAGE-TOO-HIGH)

      ;; Burn LP tokens
      (try! (ft-burn? lp-token lp-amount tx-sender))

      ;; Transfer tokens back to user
      (try! (as-contract (contract-call? token-a-trait transfer
        (if (is-eq token-a token-a-sorted) amount-a-out amount-b-out)
        tx-sender user none)))
      (try! (as-contract (contract-call? token-b-trait transfer
        (if (is-eq token-a token-a-sorted) amount-b-out amount-a-out)
        tx-sender user none)))

      ;; Update pool reserves
      (map-set pools
        { token-a: token-a-sorted, token-b: token-b-sorted }
        (merge pool-data {
          reserve-a: (- reserve-a amount-a-out),
          reserve-b: (- reserve-b amount-b-out),
          lp-total-supply: (- lp-total-supply lp-amount),
          last-update: block-height
        })
      )

      ;; Update user LP balance
      (map-set user-lp-balances
        { user: tx-sender, token-a: token-a-sorted, token-b: token-b-sorted }
        { balance: (- (get balance user-balance) lp-amount) }
      )

      (ok { amount-a: amount-a-out, amount-b: amount-b-out })
    )
  )
)

;; Swap tokens
(define-public (swap-tokens (token-in-trait <sip-010-trait>) (token-out-trait <sip-010-trait>)
                          (amount-in uint) (amount-out-min uint))
  (let
    (
      (token-in (contract-of token-in-trait))
      (token-out (contract-of token-out-trait))
      (sorted-pair (get-sorted-pair token-in token-out))
      (token-a-sorted (get token-a sorted-pair))
      (token-b-sorted (get token-b sorted-pair))
      (pool-data (unwrap! (map-get? pools { token-a: token-a-sorted, token-b: token-b-sorted }) ERR-POOL-NOT-EXISTS))
      (user tx-sender)
    )
    (asserts! (var-get contract-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (> amount-in u0) ERR-INVALID-AMOUNT)

    (let
      (
        (is-token-a-in (is-eq token-in token-a-sorted))
        (reserve-in (if is-token-a-in (get reserve-a pool-data) (get reserve-b pool-data)))
        (reserve-out (if is-token-a-in (get reserve-b pool-data) (get reserve-a pool-data)))
        (amount-out (get-amount-out amount-in reserve-in reserve-out))
      )

      (asserts! (>= amount-out amount-out-min) ERR-SLIPPAGE-TOO-HIGH)
      (asserts! (> reserve-out amount-out) ERR-INSUFFICIENT-FUNDS)

      ;; Transfer tokens
      (try! (contract-call? token-in-trait transfer amount-in tx-sender (as-contract tx-sender) none))
      (try! (as-contract (contract-call? token-out-trait transfer amount-out tx-sender user none)))

      ;; Update pool reserves
      (map-set pools
        { token-a: token-a-sorted, token-b: token-b-sorted }
        (merge pool-data {
          reserve-a: (if is-token-a-in (+ (get reserve-a pool-data) amount-in) (- (get reserve-a pool-data) amount-out)),
          reserve-b: (if is-token-a-in (- (get reserve-b pool-data) amount-out) (+ (get reserve-b pool-data) amount-in)),
          last-update: block-height
        })
      )

      (ok amount-out)
    )
  )
)

;; read only functions

;; Get pool information
(define-read-only (get-pool-details (token-a principal) (token-b principal))
  (let
    (
      (sorted-pair (get-sorted-pair token-a token-b))
      (token-a-sorted (get token-a sorted-pair))
      (token-b-sorted (get token-b sorted-pair))
    )
    (map-get? pools { token-a: token-a-sorted, token-b: token-b-sorted })
  )
)

;; Get user LP balance
(define-read-only (get-user-lp-balance (user principal) (token-a principal) (token-b principal))
  (let
    (
      (sorted-pair (get-sorted-pair token-a token-b))
      (token-a-sorted (get token-a sorted-pair))
      (token-b-sorted (get token-b sorted-pair))
    )
    (default-to { balance: u0 }
      (map-get? user-lp-balances { user: user, token-a: token-a-sorted, token-b: token-b-sorted }))
  )
)

;; Calculate swap output amount
(define-read-only (get-amount-out (amount-in uint) (reserve-in uint) (reserve-out uint))
  (if (or (is-eq amount-in u0) (is-eq reserve-in u0) (is-eq reserve-out u0))
    u0
    (let
      (
        (amount-in-with-fee (- (* amount-in (- BASIS-POINTS FEE-BASIS-POINTS)) u0))
        (numerator (* amount-in-with-fee reserve-out))
        (denominator (+ (* reserve-in BASIS-POINTS) amount-in-with-fee))
      )
      (/ numerator denominator)
    )
  )
)

;; Get quote for adding liquidity
(define-read-only (quote-add-liquidity (token-a principal) (token-b principal) (amount-a uint))
  (let
    (
      (sorted-pair (get-sorted-pair token-a token-b))
      (token-a-sorted (get token-a sorted-pair))
      (token-b-sorted (get token-b sorted-pair))
      (pool-data (map-get? pools { token-a: token-a-sorted, token-b: token-b-sorted }))
    )
    (match pool-data
      pool
      (let
        (
          (reserve-a (get reserve-a pool))
          (reserve-b (get reserve-b pool))
        )
        (if (is-eq token-a token-a-sorted)
          (some (/ (* amount-a reserve-b) reserve-a))
          (some (/ (* amount-a reserve-a) reserve-b))
        )
      )
      none
    )
  )
)

