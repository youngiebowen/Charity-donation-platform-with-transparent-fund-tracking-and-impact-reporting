;; Charity Donation Platform Smart Contract
;; Transparent fund tracking and impact reporting without block height dependency

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-CHARITY-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT-FUNDS (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-CHARITY-ALREADY-EXISTS (err u104))
(define-constant ERR-DONATION-NOT-FOUND (err u105))
(define-constant ERR-REPORT-NOT-FOUND (err u106))
(define-constant ERR-INVALID-STATUS (err u107))

;; Contract owner
(define-data-var contract-owner principal tx-sender)

;; Global counters for unique IDs
(define-data-var charity-counter uint u0)
(define-data-var donation-counter uint u0)
(define-data-var report-counter uint u0)
(define-data-var transaction-counter uint u0)

;; Charity status constants
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-SUSPENDED u2)
(define-constant STATUS-CLOSED u3)

;; Data structures
(define-map charities
    uint
    {
        name: (string-ascii 100),
        description: (string-ascii 500),
        wallet: principal,
        status: uint,
        total-raised: uint,
        total-donors: uint,
        created-at: uint,
        category: (string-ascii 50)
    }
)

(define-map donations
    uint
    {
        charity-id: uint,
        donor: principal,
        amount: uint,
        timestamp: uint,
        message: (string-ascii 200),
        transaction-id: uint
    }
)

(define-map impact-reports
    uint
    {
        charity-id: uint,
        title: (string-ascii 100),
        description: (string-ascii 1000),
        funds-used: uint,
        beneficiaries-count: uint,
        timestamp: uint,
        evidence-hash: (string-ascii 64),
        reporter: principal
    }
)

(define-map charity-donors
    { charity-id: uint, donor: principal }
    {
        total-donated: uint,
        donation-count: uint,
        first-donation: uint,
        last-donation: uint
    }
)

(define-map fund-allocations
    uint
    {
        charity-id: uint,
        amount: uint,
        purpose: (string-ascii 200),
        allocated-at: uint,
        status: (string-ascii 20),
        transaction-id: uint
    }
)

;; Helper functions
(define-private (get-current-timestamp)
    (unwrap-panic (get-stacks-block-info? time u1))
)

;; Helper function to increment and return next counter value
(define-private (get-next-charity-id)
    (let ((current (var-get charity-counter)))
        (var-set charity-counter (+ current u1))
        (+ current u1)
    )
)

(define-private (get-next-donation-id)
    (let ((current (var-get donation-counter)))
        (var-set donation-counter (+ current u1))
        (+ current u1)
    )
)

(define-private (get-next-report-id)
    (let ((current (var-get report-counter)))
        (var-set report-counter (+ current u1))
        (+ current u1)
    )
)

(define-private (get-next-transaction-id)
    (let ((current (var-get transaction-counter)))
        (var-set transaction-counter (+ current u1))
        (+ current u1)
    )
)

;; Public functions

;; Register a new charity
(define-public (register-charity 
    (name (string-ascii 100))
    (description (string-ascii 500))
    (wallet principal)
    (category (string-ascii 50))
)
    (let (
        (charity-id (get-next-charity-id))
        (timestamp (get-current-timestamp))
    )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        
        (map-set charities charity-id {
            name: name,
            description: description,
            wallet: wallet,
            status: STATUS-ACTIVE,
            total-raised: u0,
            total-donors: u0,
            created-at: timestamp,
            category: category
        })
        
        (print {
            event: "charity-registered",
            charity-id: charity-id,
            name: name,
            wallet: wallet,
            timestamp: timestamp
        })
        
        (ok charity-id)
    )
)

;; Make a donation to a charity
(define-public (donate (charity-id uint) (amount uint) (message (string-ascii 200)))
    (let (
        (charity (unwrap! (map-get? charities charity-id) ERR-CHARITY-NOT-FOUND))
        (donation-id (get-next-donation-id))
        (transaction-id (get-next-transaction-id))
        (timestamp (get-current-timestamp))
        (donor tx-sender)
    )
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        (asserts! (is-eq (get status charity) STATUS-ACTIVE) ERR-INVALID-STATUS)
        
        ;; Transfer STX to charity wallet
        (try! (stx-transfer? amount tx-sender (get wallet charity)))
        
        ;; Record donation
        (map-set donations donation-id {
            charity-id: charity-id,
            donor: donor,
            amount: amount,
            timestamp: timestamp,
            message: message,
            transaction-id: transaction-id
        })
        
        ;; Update charity totals
        (map-set charities charity-id
            (merge charity {
                total-raised: (+ (get total-raised charity) amount),
                total-donors: (if (is-none (map-get? charity-donors { charity-id: charity-id, donor: donor }))
                                (+ (get total-donors charity) u1)
                                (get total-donors charity))
            })
        )
        
        ;; Update donor statistics
        (match (map-get? charity-donors { charity-id: charity-id, donor: donor })
            existing-donor (map-set charity-donors { charity-id: charity-id, donor: donor }
                {
                    total-donated: (+ (get total-donated existing-donor) amount),
                    donation-count: (+ (get donation-count existing-donor) u1),
                    first-donation: (get first-donation existing-donor),
                    last-donation: timestamp
                }
            )
            (map-set charity-donors { charity-id: charity-id, donor: donor }
                {
                    total-donated: amount,
                    donation-count: u1,
                    first-donation: timestamp,
                    last-donation: timestamp
                }
            )
        )
        
        (print {
            event: "donation-made",
            donation-id: donation-id,
            charity-id: charity-id,
            donor: donor,
            amount: amount,
            timestamp: timestamp,
            transaction-id: transaction-id
        })
        
        (ok donation-id)
    )
)

;; Submit impact report
(define-public (submit-impact-report
    (charity-id uint)
    (title (string-ascii 100))
    (description (string-ascii 1000))
    (funds-used uint)
    (beneficiaries-count uint)
    (evidence-hash (string-ascii 64))
)
    (let (
        (charity (unwrap! (map-get? charities charity-id) ERR-CHARITY-NOT-FOUND))
        (report-id (get-next-report-id))
        (timestamp (get-current-timestamp))
    )
        (asserts! (is-eq tx-sender (get wallet charity)) ERR-NOT-AUTHORIZED)
        (asserts! (<= funds-used (get total-raised charity)) ERR-INSUFFICIENT-FUNDS)
        
        (map-set impact-reports report-id {
            charity-id: charity-id,
            title: title,
            description: description,
            funds-used: funds-used,
            beneficiaries-count: beneficiaries-count,
            timestamp: timestamp,
            evidence-hash: evidence-hash,
            reporter: tx-sender
        })
        
        (print {
            event: "impact-report-submitted",
            report-id: report-id,
            charity-id: charity-id,
            funds-used: funds-used,
            beneficiaries-count: beneficiaries-count,
            timestamp: timestamp
        })
        
        (ok report-id)
    )
)

;; Allocate funds for specific purpose
(define-public (allocate-funds
    (charity-id uint)
    (amount uint)
    (purpose (string-ascii 200))
)
    (let (
        (charity (unwrap! (map-get? charities charity-id) ERR-CHARITY-NOT-FOUND))
        (allocation-id (get-next-transaction-id))
        (timestamp (get-current-timestamp))
    )
        (asserts! (is-eq tx-sender (get wallet charity)) ERR-NOT-AUTHORIZED)
        (asserts! (<= amount (get total-raised charity)) ERR-INSUFFICIENT-FUNDS)
        
        (map-set fund-allocations allocation-id {
            charity-id: charity-id,
            amount: amount,
            purpose: purpose,
            allocated-at: timestamp,
            status: "allocated",
            transaction-id: allocation-id
        })
        
        (print {
            event: "funds-allocated",
            allocation-id: allocation-id,
            charity-id: charity-id,
            amount: amount,
            purpose: purpose,
            timestamp: timestamp
        })
        
        (ok allocation-id)
    )
)

;; Update charity status
(define-public (update-charity-status (charity-id uint) (new-status uint))
    (let ((charity (unwrap! (map-get? charities charity-id) ERR-CHARITY-NOT-FOUND)))
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        
        (map-set charities charity-id
            (merge charity { status: new-status })
        )
        
        (print {
            event: "charity-status-updated",
            charity-id: charity-id,
            new-status: new-status,
            timestamp: (get-current-timestamp)
        })
        
        (ok true)
    )
)

;; Read-only functions

;; Get charity information
(define-read-only (get-charity (charity-id uint))
    (map-get? charities charity-id)
)

;; Get donation information
(define-read-only (get-donation (donation-id uint))
    (map-get? donations donation-id)
)

;; Get impact report
(define-read-only (get-impact-report (report-id uint))
    (map-get? impact-reports report-id)
)

;; Get donor statistics for a charity
(define-read-only (get-donor-stats (charity-id uint) (donor principal))
    (map-get? charity-donors { charity-id: charity-id, donor: donor })
)

;; Get fund allocation
(define-read-only (get-fund-allocation (allocation-id uint))
    (map-get? fund-allocations allocation-id)
)

;; Get total donations for a charity
(define-read-only (get-charity-total-raised (charity-id uint))
    (match (map-get? charities charity-id)
        charity (ok (get total-raised charity))
        ERR-CHARITY-NOT-FOUND
    )
)

;; Get charity transparency score (based on reports vs funds raised)
(define-read-only (calculate-transparency-score (charity-id uint))
    (let (
        (charity (unwrap! (map-get? charities charity-id) ERR-CHARITY-NOT-FOUND))
        (total-raised (get total-raised charity))
    )
        (if (is-eq total-raised u0)
            (ok u100)  ;; New charity gets full score
            ;; This is a simplified transparency calculation
            ;; In practice, you'd iterate through all reports for this charity
            (ok u85)  ;; Placeholder calculation
        )
    )
)

;; Check if charity is active
(define-read-only (is-charity-active (charity-id uint))
    (match (map-get? charities charity-id)
        charity (ok (is-eq (get status charity) STATUS-ACTIVE))
        ERR-CHARITY-NOT-FOUND
    )
)

;; Get contract statistics
(define-read-only (get-platform-stats)
    {
        total-charities: (var-get charity-counter),
        total-donations: (var-get donation-counter),
        total-reports: (var-get report-counter),
        total-transactions: (var-get transaction-counter)
    }
)

;; Get contract owner
(define-read-only (get-contract-owner)
    (var-get contract-owner)
)

;; Transfer contract ownership
(define-public (transfer-ownership (new-owner principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (var-set contract-owner new-owner)
        (print {
            event: "ownership-transferred",
            old-owner: tx-sender,
            new-owner: new-owner,
            timestamp: (get-current-timestamp)
        })
        (ok true)
    )
)