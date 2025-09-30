;; Rewards Hub Contract
;; Issue universal loyalty tokens, enable cross-platform redemption,
;; manage business partnerships, and track customer engagement across multiple brands

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INSUFFICIENT-POINTS (err u101))
(define-constant ERR-BUSINESS-NOT-FOUND (err u102))
(define-constant ERR-CUSTOMER-NOT-FOUND (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-PARTNERSHIP-NOT-FOUND (err u105))
(define-constant ERR-ALREADY-REGISTERED (err u106))
(define-constant ERR-TRANSFER-FAILED (err u107))
(define-constant ERR-INVALID-TIER (err u108))
(define-constant ERR-EXPIRED-PROMOTION (err u109))

;; Business Tier Constants
(define-constant TIER-COMMUNITY u1)
(define-constant TIER-STANDARD u2)
(define-constant TIER-ANCHOR u3)

;; Loyalty Status Constants
(define-constant STATUS-BRONZE u1)
(define-constant STATUS-SILVER u2)
(define-constant STATUS-GOLD u3)
(define-constant STATUS-PLATINUM u4)

;; Point Conversion Rates
(define-constant BASE-POINT-VALUE u100) ;; 100 micro-STX per point
(define-constant BONUS-MULTIPLIER u150) ;; 1.5x for special promotions

;; Data Variables
(define-data-var business-counter uint u0)
(define-data-var partnership-counter uint u0)
(define-data-var promotion-counter uint u0)
(define-data-var total-points-issued uint u0)
(define-data-var total-points-redeemed uint u0)

;; Data Maps
(define-map businesses
  principal
  {
    name: (string-utf8 50),
    category: (string-utf8 30),
    tier: uint,
    points-per-dollar: uint,
    total-customers: uint,
    total-points-issued: uint,
    total-points-redeemed: uint,
    website: (string-utf8 100),
    is-active: bool,
    joined-at: uint
  }
)

(define-map customer-balances
  principal
  uint
)

(define-map customer-profiles
  principal
  {
    total-earned: uint,
    total-spent: uint,
    loyalty-status: uint,
    favorite-categories: (list 3 (string-utf8 30)),
    last-activity: uint,
    referral-count: uint
  }
)

(define-map business-partnerships
  uint
  {
    business-a: principal,
    business-b: principal,
    bonus-rate: uint,
    revenue-share: uint,
    created-at: uint,
    is-active: bool
  }
)

(define-map customer-business-history
  { customer: principal, business: principal }
  {
    total-transactions: uint,
    total-points-earned: uint,
    total-points-spent: uint,
    last-transaction: uint,
    loyalty-level: uint
  }
)

(define-map point-transactions
  uint
  {
    customer: principal,
    business: principal,
    amount: uint,
    transaction-type: (string-ascii 10), ;; "earn" or "redeem"
    description: (string-utf8 100),
    timestamp: uint
  }
)

(define-map promotions
  uint
  {
    business: principal,
    title: (string-utf8 50),
    bonus-multiplier: uint,
    min-purchase: uint,
    start-time: uint,
    end-time: uint,
    max-redemptions: uint,
    current-redemptions: uint,
    is-active: bool
  }
)

(define-data-var transaction-counter uint u0)

;; Private Functions
(define-private (is-registered-business (business principal))
  (match (map-get? businesses business)
    business-info (get is-active business-info)
    false
  )
)

(define-private (calculate-loyalty-status (total-earned uint))
  (if (>= total-earned u10000)
    STATUS-PLATINUM
    (if (>= total-earned u5000)
      STATUS-GOLD
      (if (>= total-earned u1000)
        STATUS-SILVER
        STATUS-BRONZE
      )
    )
  )
)

(define-private (apply-tier-bonus (base-points uint) (tier uint))
  (if (is-eq tier TIER-ANCHOR)
    (+ base-points (/ base-points u2)) ;; 50% bonus for anchor merchants
    (if (is-eq tier TIER-STANDARD)
      (+ base-points (/ base-points u4)) ;; 25% bonus for standard merchants
      base-points ;; No bonus for community merchants
    )
  )
)

(define-private (record-transaction (customer principal) (business principal) (amount uint) (tx-type (string-ascii 10)) (description (string-utf8 100)))
  (let (
    (tx-id (+ (var-get transaction-counter) u1))
  )
    (map-set point-transactions
      tx-id
      {
        customer: customer,
        business: business,
        amount: amount,
        transaction-type: tx-type,
        description: description,
        timestamp: block-height
      }
    )
    (var-set transaction-counter tx-id)
    tx-id
  )
)

;; Public Functions
(define-public (register-business
    (name (string-utf8 50))
    (category (string-utf8 30))
    (tier uint)
    (points-per-dollar uint)
    (website (string-utf8 100))
  )
  (begin
    (asserts! (not (is-registered-business tx-sender)) ERR-ALREADY-REGISTERED)
    (asserts! (and (>= tier TIER-COMMUNITY) (<= tier TIER-ANCHOR)) ERR-INVALID-TIER)
    
    (map-set businesses
      tx-sender
      {
        name: name,
        category: category,
        tier: tier,
        points-per-dollar: points-per-dollar,
        total-customers: u0,
        total-points-issued: u0,
        total-points-redeemed: u0,
        website: website,
        is-active: true,
        joined-at: block-height
      }
    )
    
    (var-set business-counter (+ (var-get business-counter) u1))
    (ok tx-sender)
  )
)

(define-public (issue-loyalty-tokens
    (customer principal)
    (base-amount uint)
    (purchase-amount uint)
    (description (string-utf8 100))
  )
  (let (
    (business-info (unwrap! (map-get? businesses tx-sender) ERR-BUSINESS-NOT-FOUND))
    (calculated-points (* purchase-amount (get points-per-dollar business-info)))
    (tier-bonus-points (apply-tier-bonus calculated-points (get tier business-info)))
    (final-points (if (> base-amount u0) base-amount tier-bonus-points))
  )
    (asserts! (is-registered-business tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> final-points u0) ERR-INVALID-AMOUNT)
    
    ;; Update customer balance
    (let (
      (current-balance (default-to u0 (map-get? customer-balances customer)))
    )
      (map-set customer-balances customer (+ current-balance final-points))
    )
    
    ;; Update customer profile
    (let (
      (current-profile (default-to
        { total-earned: u0, total-spent: u0, loyalty-status: STATUS-BRONZE, 
          favorite-categories: (list), last-activity: u0, referral-count: u0 }
        (map-get? customer-profiles customer)
      ))
      (new-total-earned (+ (get total-earned current-profile) final-points))
    )
      (map-set customer-profiles
        customer
        {
          total-earned: new-total-earned,
          total-spent: (get total-spent current-profile),
          loyalty-status: (calculate-loyalty-status new-total-earned),
          favorite-categories: (get favorite-categories current-profile),
          last-activity: block-height,
          referral-count: (get referral-count current-profile)
        }
      )
    )
    
    ;; Update business-customer relationship
    (let (
      (history-key { customer: customer, business: tx-sender })
      (current-history (default-to
        { total-transactions: u0, total-points-earned: u0, total-points-spent: u0,
          last-transaction: u0, loyalty-level: u1 }
        (map-get? customer-business-history history-key)
      ))
    )
      (map-set customer-business-history
        history-key
        {
          total-transactions: (+ (get total-transactions current-history) u1),
          total-points-earned: (+ (get total-points-earned current-history) final-points),
          total-points-spent: (get total-points-spent current-history),
          last-transaction: block-height,
          loyalty-level: (get loyalty-level current-history)
        }
      )
    )
    
    ;; Update business stats
    (map-set businesses
      tx-sender
      (merge business-info
        {
          total-points-issued: (+ (get total-points-issued business-info) final-points),
          total-customers: (+ (get total-customers business-info) u1)
        }
      )
    )
    
    ;; Record transaction
    (record-transaction customer tx-sender final-points "earn" description)
    
    ;; Update global stats
    (var-set total-points-issued (+ (var-get total-points-issued) final-points))
    
    (ok final-points)
  )
)

(define-public (redeem-points
    (customer principal)
    (amount uint)
    (description (string-utf8 100))
  )
  (let (
    (business-info (unwrap! (map-get? businesses tx-sender) ERR-BUSINESS-NOT-FOUND))
    (customer-balance (default-to u0 (map-get? customer-balances customer)))
  )
    (asserts! (is-registered-business tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= customer-balance amount) ERR-INSUFFICIENT-POINTS)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    ;; Update customer balance
    (map-set customer-balances customer (- customer-balance amount))
    
    ;; Update customer profile
    (let (
      (current-profile (unwrap-panic (map-get? customer-profiles customer)))
    )
      (map-set customer-profiles
        customer
        (merge current-profile
          {
            total-spent: (+ (get total-spent current-profile) amount),
            last-activity: block-height
          }
        )
      )
    )
    
    ;; Update business-customer history
    (let (
      (history-key { customer: customer, business: tx-sender })
      (current-history (default-to
        { total-transactions: u0, total-points-earned: u0, total-points-spent: u0,
          last-transaction: u0, loyalty-level: u1 }
        (map-get? customer-business-history history-key)
      ))
    )
      (map-set customer-business-history
        history-key
        (merge current-history
          {
            total-points-spent: (+ (get total-points-spent current-history) amount),
            last-transaction: block-height
          }
        )
      )
    )
    
    ;; Update business stats
    (map-set businesses
      tx-sender
      (merge business-info
        { total-points-redeemed: (+ (get total-points-redeemed business-info) amount) }
      )
    )
    
    ;; Record transaction
    (record-transaction customer tx-sender amount "redeem" description)
    
    ;; Update global stats
    (var-set total-points-redeemed (+ (var-get total-points-redeemed) amount))
    
    (ok amount)
  )
)

(define-public (transfer-points
    (recipient principal)
    (amount uint)
  )
  (let (
    (sender-balance (default-to u0 (map-get? customer-balances tx-sender)))
    (recipient-balance (default-to u0 (map-get? customer-balances recipient)))
  )
    (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-POINTS)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    ;; Update balances
    (map-set customer-balances tx-sender (- sender-balance amount))
    (map-set customer-balances recipient (+ recipient-balance amount))
    
    ;; Record transaction for sender
    (record-transaction tx-sender CONTRACT-OWNER amount "transfer" u"Points transferred")
    
    (ok amount)
  )
)

(define-public (create-partnership
    (partner-business principal)
    (bonus-rate uint)
    (revenue-share uint)
  )
  (let (
    (partnership-id (+ (var-get partnership-counter) u1))
  )
    (asserts! (is-registered-business tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-registered-business partner-business) ERR-BUSINESS-NOT-FOUND)
    
    (map-set business-partnerships
      partnership-id
      {
        business-a: tx-sender,
        business-b: partner-business,
        bonus-rate: bonus-rate,
        revenue-share: revenue-share,
        created-at: block-height,
        is-active: true
      }
    )
    
    (var-set partnership-counter partnership-id)
    (ok partnership-id)
  )
)

(define-public (create-promotion
    (title (string-utf8 50))
    (bonus-multiplier uint)
    (min-purchase uint)
    (duration-blocks uint)
    (max-redemptions uint)
  )
  (let (
    (promotion-id (+ (var-get promotion-counter) u1))
  )
    (asserts! (is-registered-business tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set promotions
      promotion-id
      {
        business: tx-sender,
        title: title,
        bonus-multiplier: bonus-multiplier,
        min-purchase: min-purchase,
        start-time: block-height,
        end-time: (+ block-height duration-blocks),
        max-redemptions: max-redemptions,
        current-redemptions: u0,
        is-active: true
      }
    )
    
    (var-set promotion-counter promotion-id)
    (ok promotion-id)
  )
)

;; Read-only functions
(define-read-only (get-customer-balance (customer principal))
  (default-to u0 (map-get? customer-balances customer))
)

(define-read-only (get-customer-profile (customer principal))
  (map-get? customer-profiles customer)
)

(define-read-only (get-business-details (business principal))
  (map-get? businesses business)
)

(define-read-only (get-partnership-details (partnership-id uint))
  (map-get? business-partnerships partnership-id)
)

(define-read-only (get-customer-business-history (customer principal) (business principal))
  (map-get? customer-business-history { customer: customer, business: business })
)

(define-read-only (get-transaction-details (tx-id uint))
  (map-get? point-transactions tx-id)
)

(define-read-only (get-promotion-details (promotion-id uint))
  (map-get? promotions promotion-id)
)

(define-read-only (calculate-rewards (purchase-amount uint) (business principal))
  (match (map-get? businesses business)
    business-info
      (let (
        (base-points (* purchase-amount (get points-per-dollar business-info)))
        (tier-bonus (apply-tier-bonus base-points (get tier business-info)))
      )
        (some tier-bonus)
      )
    none
  )
)

(define-read-only (get-ecosystem-stats)
  {
    total-businesses: (var-get business-counter),
    total-partnerships: (var-get partnership-counter),
    total-promotions: (var-get promotion-counter),
    total-points-issued: (var-get total-points-issued),
    total-points-redeemed: (var-get total-points-redeemed),
    total-transactions: (var-get transaction-counter)
  }
)
