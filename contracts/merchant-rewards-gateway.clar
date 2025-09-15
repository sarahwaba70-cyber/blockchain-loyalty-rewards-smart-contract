;; Merchant Rewards Gateway Smart Contract
;; Enables businesses to integrate with the loyalty network, configure reward structures,
;; manage point issuance campaigns, and access customer engagement analytics

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1001))
(define-constant ERR_MERCHANT_NOT_FOUND (err u1002))
(define-constant ERR_INSUFFICIENT_BALANCE (err u1003))
(define-constant ERR_INVALID_AMOUNT (err u1004))
(define-constant ERR_MERCHANT_ALREADY_EXISTS (err u1005))
(define-constant ERR_RATE_LIMIT_EXCEEDED (err u1007))
(define-constant ERR_INVALID_TRANSFER (err u1009))
(define-constant ERR_CONTRACT_PAUSED (err u1010))

;; Data Variables
(define-data-var next-merchant-id uint u1)
(define-data-var total-points-issued uint u0)
(define-data-var total-points-redeemed uint u0)
(define-data-var contract-paused bool false)
(define-data-var minimum-merchant-stake uint u1000000) ;; 1 STX in micro-STX

;; Data Maps
(define-map merchants
    uint
    {
        name: (string-ascii 50),
        owner: principal,
        reward-rate: uint,
        active: bool,
        total-issued: uint,
        total-redeemed: uint,
        created-at: uint,
        stake-amount: uint,
        category: (string-ascii 20),
        contact-email: (string-ascii 100)
    }
)

(define-map merchant-principals
    principal
    uint
)

(define-map customer-balances
    { customer: principal, merchant: uint }
    uint
)

(define-map customer-total-balances
    principal
    uint
)

(define-map customer-transaction-history
    { customer: principal, transaction-id: uint }
    {
        merchant-id: uint,
        amount: uint,
        transaction-type: (string-ascii 10),
        timestamp: uint,
        description: (string-ascii 200)
    }
)

(define-map customer-next-transaction-id
    principal
    uint
)

(define-map merchant-analytics
    uint
    {
        total-customers: uint,
        avg-transaction-amount: uint,
        peak-usage-hour: uint,
        retention-rate: uint,
        last-updated: uint
    }
)

(define-map loyalty-campaigns
    { merchant-id: uint, campaign-id: uint }
    {
        name: (string-ascii 100),
        bonus-rate: uint,
        start-time: uint,
        end-time: uint,
        active: bool,
        total-participants: uint,
        budget-remaining: uint
    }
)

(define-map merchant-next-campaign-id
    uint
    uint
)

;; Authorization Functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (is-merchant-owner (merchant-id uint))
    (match (map-get? merchants merchant-id)
        merchant-data (is-eq tx-sender (get owner merchant-data))
        false
    )
)

(define-private (check-contract-not-paused)
    (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
)

;; Merchant Management Functions
(define-public (register-merchant 
    (name (string-ascii 50)) 
    (category (string-ascii 20))
    (contact-email (string-ascii 100))
    (initial-reward-rate uint)
)
    (let (
        (merchant-id (var-get next-merchant-id))
        (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
        (try! (check-contract-not-paused))
        (asserts! (is-none (map-get? merchant-principals tx-sender)) ERR_MERCHANT_ALREADY_EXISTS)
        (asserts! (> initial-reward-rate u0) ERR_INVALID_AMOUNT)
        (asserts! (<= initial-reward-rate u10000) ERR_INVALID_AMOUNT) ;; Max 100x multiplier
        
        ;; Require minimum stake
        (try! (stx-transfer? (var-get minimum-merchant-stake) tx-sender (as-contract tx-sender)))
        
        ;; Register the merchant
        (map-set merchants merchant-id {
            name: name,
            owner: tx-sender,
            reward-rate: initial-reward-rate,
            active: true,
            total-issued: u0,
            total-redeemed: u0,
            created-at: current-time,
            stake-amount: (var-get minimum-merchant-stake),
            category: category,
            contact-email: contact-email
        })
        (map-set merchant-principals tx-sender merchant-id)
        (map-set merchant-analytics merchant-id {
            total-customers: u0,
            avg-transaction-amount: u0,
            peak-usage-hour: u12,
            retention-rate: u0,
            last-updated: current-time
        })
        (map-set merchant-next-campaign-id merchant-id u1)
        
        ;; Update global state
        (var-set next-merchant-id (+ merchant-id u1))
        
        (print { event: "merchant-registered", merchant-id: merchant-id, name: name, category: category })
        (ok merchant-id)
    )
)

(define-public (update-reward-rate (merchant-id uint) (new-rate uint))
    (let (
        (merchant-data (unwrap! (map-get? merchants merchant-id) ERR_MERCHANT_NOT_FOUND))
    )
        (try! (check-contract-not-paused))
        (asserts! (is-merchant-owner merchant-id) ERR_UNAUTHORIZED)
        (asserts! (> new-rate u0) ERR_INVALID_AMOUNT)
        (asserts! (<= new-rate u10000) ERR_INVALID_AMOUNT)
        
        (map-set merchants merchant-id (merge merchant-data { reward-rate: new-rate }))
        (print { event: "reward-rate-updated", merchant-id: merchant-id, new-rate: new-rate })
        (ok true)
    )
)

;; Point Management Functions
(define-public (issue-points (customer principal) (amount uint) (merchant-id uint) (description (string-ascii 200)))
    (let (
        (merchant-data (unwrap! (map-get? merchants merchant-id) ERR_MERCHANT_NOT_FOUND))
        (current-balance (default-to u0 (map-get? customer-balances { customer: customer, merchant: merchant-id })))
        (current-total (default-to u0 (map-get? customer-total-balances customer)))
        (transaction-id (default-to u1 (map-get? customer-next-transaction-id customer)))
        (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
        (final-amount (* amount (get reward-rate merchant-data)))
    )
        (try! (check-contract-not-paused))
        (asserts! (is-merchant-owner merchant-id) ERR_UNAUTHORIZED)
        (asserts! (get active merchant-data) ERR_MERCHANT_NOT_FOUND)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (<= amount u1000000) ERR_INVALID_AMOUNT) ;; Reasonable upper limit
        
        ;; Update customer balances
        (map-set customer-balances 
            { customer: customer, merchant: merchant-id } 
            (+ current-balance final-amount))
        (map-set customer-total-balances customer (+ current-total final-amount))
        
        ;; Record transaction history
        (map-set customer-transaction-history
            { customer: customer, transaction-id: transaction-id }
            {
                merchant-id: merchant-id,
                amount: final-amount,
                transaction-type: "issue",
                timestamp: current-time,
                description: description
            }
        )
        (map-set customer-next-transaction-id customer (+ transaction-id u1))
        
        ;; Update merchant statistics
        (map-set merchants merchant-id 
            (merge merchant-data { total-issued: (+ (get total-issued merchant-data) final-amount) }))
        
        ;; Update global statistics
        (var-set total-points-issued (+ (var-get total-points-issued) final-amount))
        
        (print { 
            event: "points-issued", 
            customer: customer, 
            merchant-id: merchant-id, 
            amount: final-amount,
            description: description
        })
        (ok final-amount)
    )
)

(define-public (redeem-points (merchant-id uint) (amount uint) (description (string-ascii 200)))
    (let (
        (merchant-data (unwrap! (map-get? merchants merchant-id) ERR_MERCHANT_NOT_FOUND))
        (current-balance (default-to u0 (map-get? customer-balances { customer: tx-sender, merchant: merchant-id })))
        (current-total (default-to u0 (map-get? customer-total-balances tx-sender)))
        (transaction-id (default-to u1 (map-get? customer-next-transaction-id tx-sender)))
        (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
        (try! (check-contract-not-paused))
        (asserts! (get active merchant-data) ERR_MERCHANT_NOT_FOUND)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (>= current-balance amount) ERR_INSUFFICIENT_BALANCE)
        
        ;; Update customer balances
        (map-set customer-balances 
            { customer: tx-sender, merchant: merchant-id } 
            (- current-balance amount))
        (map-set customer-total-balances tx-sender (- current-total amount))
        
        ;; Record transaction history
        (map-set customer-transaction-history
            { customer: tx-sender, transaction-id: transaction-id }
            {
                merchant-id: merchant-id,
                amount: amount,
                transaction-type: "redeem",
                timestamp: current-time,
                description: description
            }
        )
        (map-set customer-next-transaction-id tx-sender (+ transaction-id u1))
        
        ;; Update merchant statistics
        (map-set merchants merchant-id 
            (merge merchant-data { total-redeemed: (+ (get total-redeemed merchant-data) amount) }))
        
        ;; Update global statistics
        (var-set total-points-redeemed (+ (var-get total-points-redeemed) amount))
        
        (print { 
            event: "points-redeemed", 
            customer: tx-sender, 
            merchant-id: merchant-id, 
            amount: amount,
            description: description
        })
        (ok true)
    )
)

(define-public (transfer-points (from-merchant uint) (to-merchant uint) (amount uint))
    (let (
        (from-merchant-data (unwrap! (map-get? merchants from-merchant) ERR_MERCHANT_NOT_FOUND))
        (to-merchant-data (unwrap! (map-get? merchants to-merchant) ERR_MERCHANT_NOT_FOUND))
        (current-from-balance (default-to u0 (map-get? customer-balances { customer: tx-sender, merchant: from-merchant })))
        (current-to-balance (default-to u0 (map-get? customer-balances { customer: tx-sender, merchant: to-merchant })))
        (transaction-id (default-to u1 (map-get? customer-next-transaction-id tx-sender)))
        (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
        (try! (check-contract-not-paused))
        (asserts! (get active from-merchant-data) ERR_MERCHANT_NOT_FOUND)
        (asserts! (get active to-merchant-data) ERR_MERCHANT_NOT_FOUND)
        (asserts! (not (is-eq from-merchant to-merchant)) ERR_INVALID_TRANSFER)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (>= current-from-balance amount) ERR_INSUFFICIENT_BALANCE)
        
        ;; Update balances
        (map-set customer-balances 
            { customer: tx-sender, merchant: from-merchant } 
            (- current-from-balance amount))
        (map-set customer-balances 
            { customer: tx-sender, merchant: to-merchant } 
            (+ current-to-balance amount))
        
        ;; Record transaction history for transfer
        (map-set customer-transaction-history
            { customer: tx-sender, transaction-id: transaction-id }
            {
                merchant-id: from-merchant,
                amount: amount,
                transaction-type: "transfer",
                timestamp: current-time,
                description: "Point transfer between merchants"
            }
        )
        (map-set customer-next-transaction-id tx-sender (+ transaction-id u1))
        
        (print { 
            event: "points-transferred", 
            customer: tx-sender, 
            from-merchant: from-merchant,
            to-merchant: to-merchant, 
            amount: amount
        })
        (ok true)
    )
)

;; Campaign Management Functions
(define-public (create-loyalty-campaign 
    (merchant-id uint)
    (name (string-ascii 100))
    (bonus-rate uint)
    (duration-hours uint)
    (budget uint)
)
    (let (
        (merchant-data (unwrap! (map-get? merchants merchant-id) ERR_MERCHANT_NOT_FOUND))
        (campaign-id (default-to u1 (map-get? merchant-next-campaign-id merchant-id)))
        (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
        (end-time (+ current-time (* duration-hours u3600)))
    )
        (try! (check-contract-not-paused))
        (asserts! (is-merchant-owner merchant-id) ERR_UNAUTHORIZED)
        (asserts! (get active merchant-data) ERR_MERCHANT_NOT_FOUND)
        (asserts! (> bonus-rate u0) ERR_INVALID_AMOUNT)
        (asserts! (> budget u0) ERR_INVALID_AMOUNT)
        (asserts! (> duration-hours u0) ERR_INVALID_AMOUNT)
        
        (map-set loyalty-campaigns
            { merchant-id: merchant-id, campaign-id: campaign-id }
            {
                name: name,
                bonus-rate: bonus-rate,
                start-time: current-time,
                end-time: end-time,
                active: true,
                total-participants: u0,
                budget-remaining: budget
            }
        )
        (map-set merchant-next-campaign-id merchant-id (+ campaign-id u1))
        
        (print { event: "campaign-created", merchant-id: merchant-id, campaign-id: campaign-id, name: name })
        (ok campaign-id)
    )
)

;; Read-only Functions
(define-read-only (get-merchant-info (merchant-id uint))
    (map-get? merchants merchant-id)
)

(define-read-only (get-customer-balance (customer principal) (merchant-id uint))
    (default-to u0 (map-get? customer-balances { customer: customer, merchant: merchant-id }))
)

(define-read-only (get-customer-total-balance (customer principal))
    (default-to u0 (map-get? customer-total-balances customer))
)

(define-read-only (get-merchant-by-principal (owner principal))
    (map-get? merchant-principals owner)
)

(define-read-only (get-transaction-history (customer principal) (transaction-id uint))
    (map-get? customer-transaction-history { customer: customer, transaction-id: transaction-id })
)

(define-read-only (get-merchant-analytics (merchant-id uint))
    (map-get? merchant-analytics merchant-id)
)

(define-read-only (get-campaign-info (merchant-id uint) (campaign-id uint))
    (map-get? loyalty-campaigns { merchant-id: merchant-id, campaign-id: campaign-id })
)

(define-read-only (get-global-stats)
    {
        total-merchants: (var-get next-merchant-id),
        total-points-issued: (var-get total-points-issued),
        total-points-redeemed: (var-get total-points-redeemed),
        contract-paused: (var-get contract-paused)
    }
)

;; Admin Functions
(define-public (pause-contract)
    (begin
        (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
        (var-set contract-paused true)
        (print { event: "contract-paused" })
        (ok true)
    )
)

(define-public (unpause-contract)
    (begin
        (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
        (var-set contract-paused false)
        (print { event: "contract-unpaused" })
        (ok true)
    )
)

(define-public (update-minimum-stake (new-minimum uint))
    (begin
        (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
        (asserts! (> new-minimum u0) ERR_INVALID_AMOUNT)
        (var-set minimum-merchant-stake new-minimum)
        (print { event: "minimum-stake-updated", new-minimum: new-minimum })
        (ok true)
    )
)
