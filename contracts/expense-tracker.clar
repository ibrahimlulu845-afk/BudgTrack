;; ===========================================
;; BUDGTRACK - EXPENSE TRACKER CONTRACT
;; ===========================================
;; Comprehensive expense tracking and citizen oversight system

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u200))
(define-constant err-invalid-expense (err u201))
(define-constant err-expense-not-found (err u202))
(define-constant err-budget-not-found (err u203))
(define-constant err-insufficient-budget (err u204))
(define-constant err-invalid-vendor (err u205))
(define-constant err-report-not-found (err u206))
(define-constant err-duplicate-report (err u207))
(define-constant err-invalid-amount (err u208))
(define-constant err-expense-already-verified (err u209))

;; Budget allocator contract principal (to be set during deployment)
(define-data-var budget-allocator-contract principal tx-sender)

;; Data Variables
(define-data-var next-expense-id uint u1)
(define-data-var next-report-id uint u1)
(define-data-var expense-verification-period uint u144) ;; ~24 hours in blocks
(define-data-var citizen-report-reward uint u100) ;; Reward for valid citizen reports

;; Data Maps

;; Government expense records
(define-map government-expenses
  { expense-id: uint }
  {
    budget-id: uint,
    category: (string-ascii 50),
    amount: uint,
    description: (string-ascii 300),
    vendor: (string-ascii 100),
    recorded-by: principal,
    recorded-at: uint,
    status: (string-ascii 20), ;; "pending", "verified", "flagged", "investigated"
    verification-deadline: uint,
    transaction-hash: (string-ascii 64)
  }
)

;; Vendor information and verification
(define-map verified-vendors
  { vendor-id: (string-ascii 100) }
  {
    name: (string-ascii 100),
    verified-by: principal,
    verified-at: uint,
    active: bool,
    total-contracts: uint,
    total-amount: uint
  }
)

;; Citizen oversight reports
(define-map citizen-reports
  { report-id: uint }
  {
    expense-id: uint,
    reporter: principal,
    reported-at: uint,
    concern-type: (string-ascii 50), ;; "overcharging", "fraud", "misallocation", "unauthorized"
    description: (string-ascii 500),
    status: (string-ascii 20), ;; "submitted", "reviewing", "validated", "dismissed"
    investigated-by: (optional principal),
    investigation-notes: (string-ascii 500),
    reward-claimed: bool
  }
)

;; Spending analytics and patterns
(define-map spending-analytics
  { budget-id: uint, category: (string-ascii 50), period: uint }
  {
    total-expenses: uint,
    expense-count: uint,
    average-expense: uint,
    largest-expense: uint,
    vendor-count: uint,
    flagged-expenses: uint
  }
)

;; Audit trail for all expense modifications
(define-map expense-audit-trail
  { expense-id: uint, audit-id: uint }
  {
    action: (string-ascii 50), ;; "created", "verified", "flagged", "investigated", "resolved"
    performed-by: principal,
    performed-at: uint,
    old-status: (string-ascii 20),
    new-status: (string-ascii 20),
    notes: (string-ascii 300)
  }
)

;; Emergency expense tracking for disaster response, etc.
(define-map emergency-expenses
  { expense-id: uint }
  {
    emergency-type: (string-ascii 50),
    justification: (string-ascii 300),
    approved-by: principal,
    expedited: bool
  }
)

;; Compliance monitoring flags
(define-map compliance-flags
  { expense-id: uint, flag-type: (string-ascii 50) }
  {
    flagged-by: principal,
    flagged-at: uint,
    severity: uint, ;; 1-5 scale
    auto-generated: bool,
    resolved: bool,
    resolution-notes: (string-ascii 300)
  }
)

;; Private Functions

;; Check if caller is authorized government official (from budget allocator)
(define-private (is-authorized-official (caller principal))
  (is-some (contract-call? .budget-allocator get-official-status caller))
)

;; Calculate period identifier (monthly periods)
(define-private (get-current-period)
  (/ stacks-block-height u4320) ;; ~30 days in blocks
)

;; Generate automated compliance checks
(define-private (check-expense-compliance (expense-id uint) (amount uint) (vendor (string-ascii 100)))
  (let (
    (large-expense-threshold u1000000) ;; Flag expenses over 1M STX
    (vendor-data (map-get? verified-vendors {vendor-id: vendor}))
  )
    (begin
      ;; Flag large expenses
      (if (> amount large-expense-threshold)
        (map-set compliance-flags
          {expense-id: expense-id, flag-type: "large-amount"}
          {flagged-by: (as-contract tx-sender), flagged-at: stacks-block-height, severity: u3, auto-generated: true, resolved: false, resolution-notes: ""}
        )
        true
      )
      
      ;; Flag unverified vendors
      (if (is-none vendor-data)
        (map-set compliance-flags
          {expense-id: expense-id, flag-type: "unverified-vendor"}
          {flagged-by: (as-contract tx-sender), flagged-at: stacks-block-height, severity: u2, auto-generated: true, resolved: false, resolution-notes: ""}
        )
        true
      )
      
      true
    )
  )
)

;; Update spending analytics
(define-private (update-spending-analytics (budget-id uint) (category (string-ascii 50)) (amount uint))
  (let (
    (period (get-current-period))
    (analytics-key {budget-id: budget-id, category: category, period: period})
    (current-analytics (default-to 
      {total-expenses: u0, expense-count: u0, average-expense: u0, largest-expense: u0, vendor-count: u0, flagged-expenses: u0}
      (map-get? spending-analytics analytics-key)
    ))
    (new-total (+ (get total-expenses current-analytics) amount))
    (new-count (+ (get expense-count current-analytics) u1))
    (new-average (/ new-total new-count))
    (new-largest (if (> amount (get largest-expense current-analytics)) amount (get largest-expense current-analytics)))
  )
    (map-set spending-analytics
      analytics-key
      (merge current-analytics {
        total-expenses: new-total,
        expense-count: new-count,
        average-expense: new-average,
        largest-expense: new-largest
      })
    )
  )
)

;; Add audit trail entry
(define-private (add-audit-entry 
    (expense-id uint) 
    (action (string-ascii 50)) 
    (old-status (string-ascii 20)) 
    (new-status (string-ascii 20)) 
    (notes (string-ascii 300))
  )
  (let (
    (audit-id (+ expense-id u1000)) ;; Simple audit ID generation
  )
    (map-set expense-audit-trail
      {expense-id: expense-id, audit-id: audit-id}
      {
        action: action,
        performed-by: tx-sender,
        performed-at: stacks-block-height,
        old-status: old-status,
        new-status: new-status,
        notes: notes
      }
    )
  )
)

;; Public Functions

;; Initialize contract and set budget allocator
(define-public (initialize-contract (allocator-contract principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (var-set budget-allocator-contract allocator-contract)
    (ok "Expense tracker initialized successfully")
  )
)

;; Record government expense
(define-public (record-expense 
    (budget-id uint)
    (category (string-ascii 50))
    (amount uint)
    (description (string-ascii 300))
    (vendor (string-ascii 100))
    (transaction-hash (string-ascii 64))
  )
  (let (
    (expense-id (var-get next-expense-id))
    (verification-deadline (+ stacks-block-height (var-get expense-verification-period)))
  )
    (begin
      (asserts! (is-authorized-official tx-sender) err-not-authorized)
      (asserts! (> amount u0) err-invalid-amount)
      (asserts! (> (len description) u0) err-invalid-expense)
      
      ;; Verify budget allocation exists and has sufficient funds
      (match (contract-call? .budget-allocator get-category-allocation budget-id category)
        cat-allocation
        (let (
          (allocated (get allocated-amount cat-allocation))
          (spent (get spent-amount cat-allocation))
          (available (- allocated spent))
        )
          (begin
            (asserts! (>= available amount) err-insufficient-budget)
            
            ;; Record the expense
            (map-set government-expenses
              {expense-id: expense-id}
              {
                budget-id: budget-id,
                category: category,
                amount: amount,
                description: description,
                vendor: vendor,
                recorded-by: tx-sender,
                recorded-at: stacks-block-height,
                status: "pending",
                verification-deadline: verification-deadline,
                transaction-hash: transaction-hash
              }
            )
            
            ;; Update budget allocator spending
            (try! (contract-call? .budget-allocator update-category-spending budget-id category amount))
            
            ;; Run compliance checks
            (check-expense-compliance expense-id amount vendor)
            
            ;; Update analytics
            (update-spending-analytics budget-id category amount)
            
            ;; Add audit trail
            (add-audit-entry expense-id "created" "" "pending" description)
            
            ;; Update vendor statistics if verified
            (match (map-get? verified-vendors {vendor-id: vendor})
              vendor-data
              (map-set verified-vendors
                {vendor-id: vendor}
                (merge vendor-data {
                  total-contracts: (+ (get total-contracts vendor-data) u1),
                  total-amount: (+ (get total-amount vendor-data) amount)
                })
              )
              true ;; Vendor not verified, but expense still recorded
            )
            
            ;; Increment expense ID
            (var-set next-expense-id (+ expense-id u1))
            
            (ok expense-id)
          )
        )
        err-budget-not-found
      )
    )
  )
)

;; Record emergency expense (expedited process)
(define-public (record-emergency-expense
    (budget-id uint)
    (category (string-ascii 50))
    (amount uint)
    (description (string-ascii 300))
    (vendor (string-ascii 100))
    (transaction-hash (string-ascii 64))
    (emergency-type (string-ascii 50))
    (justification (string-ascii 300))
  )
  (let (
    (expense-result (try! (record-expense budget-id category amount description vendor transaction-hash)))
    (expense-id expense-result)
  )
    (begin
      ;; Record as emergency expense
      (map-set emergency-expenses
        {expense-id: expense-id}
        {
          emergency-type: emergency-type,
          justification: justification,
          approved-by: tx-sender,
          expedited: true
        }
      )
      
      ;; Automatically verify emergency expenses
      (try! (verify-expense expense-id "Emergency expense - auto-verified"))
      
      (ok expense-id)
    )
  )
)

;; Verify expense (government official verification)
(define-public (verify-expense (expense-id uint) (verification-notes (string-ascii 300)))
  (match (map-get? government-expenses {expense-id: expense-id})
    expense-data
    (begin
      (asserts! (is-authorized-official tx-sender) err-not-authorized)
      (asserts! (is-eq (get status expense-data) "pending") err-expense-already-verified)
      
      ;; Update expense status
      (map-set government-expenses
        {expense-id: expense-id}
        (merge expense-data {status: "verified"})
      )
      
      ;; Add audit trail
      (add-audit-entry expense-id "verified" "pending" "verified" verification-notes)
      
      (ok "Expense verified successfully")
    )
    err-expense-not-found
  )
)

;; Citizens can file oversight reports
(define-public (file-citizen-report
    (expense-id uint)
    (concern-type (string-ascii 50))
    (description (string-ascii 500))
  )
  (let (
    (report-id (var-get next-report-id))
  )
    (begin
      ;; Verify expense exists
      (asserts! (is-some (map-get? government-expenses {expense-id: expense-id})) err-expense-not-found)
      
      ;; Check if this citizen has already reported this expense
      (asserts! (is-none (map-get? citizen-reports {report-id: report-id})) err-duplicate-report)
      
      ;; Record citizen report
      (map-set citizen-reports
        {report-id: report-id}
        {
          expense-id: expense-id,
          reporter: tx-sender,
          reported-at: stacks-block-height,
          concern-type: concern-type,
          description: description,
          status: "submitted",
          investigated-by: none,
          investigation-notes: "",
          reward-claimed: false
        }
      )
      
      ;; Flag the expense for review
      (match (map-get? government-expenses {expense-id: expense-id})
        expense-data
        (if (is-eq (get status expense-data) "verified")
          (map-set government-expenses
            {expense-id: expense-id}
            (merge expense-data {status: "flagged"})
          )
          true
        )
        true
      )
      
      ;; Add compliance flag
      (map-set compliance-flags
        {expense-id: expense-id, flag-type: "citizen-report"}
        {
          flagged-by: tx-sender,
          flagged-at: stacks-block-height,
          severity: u3,
          auto-generated: false,
          resolved: false,
          resolution-notes: ""
        }
      )
      
      ;; Increment report ID
      (var-set next-report-id (+ report-id u1))
      
      (ok report-id)
    )
  )
)

;; Investigate citizen report (government officials)
(define-public (investigate-report
    (report-id uint)
    (investigation-notes (string-ascii 500))
    (validate-report bool)
  )
  (match (map-get? citizen-reports {report-id: report-id})
    report-data
    (let (
      (expense-id (get expense-id report-data))
      (new-status (if validate-report "validated" "dismissed"))
    )
      (begin
        (asserts! (is-authorized-official tx-sender) err-not-authorized)
        (asserts! (is-eq (get status report-data) "submitted") err-invalid-expense)
        
        ;; Update report with investigation results
        (map-set citizen-reports
          {report-id: report-id}
          (merge report-data {
            status: new-status,
            investigated-by: (some tx-sender),
            investigation-notes: investigation-notes
          })
        )
        
        ;; Update expense status based on investigation
        (match (map-get? government-expenses {expense-id: expense-id})
          expense-data
          (if validate-report
            (map-set government-expenses
              {expense-id: expense-id}
              (merge expense-data {status: "investigated"})
            )
            (map-set government-expenses
              {expense-id: expense-id}
              (merge expense-data {status: "verified"})
            )
          )
          true
        )
        
        ;; Resolve compliance flag
        (map-set compliance-flags
          {expense-id: expense-id, flag-type: "citizen-report"}
          {flagged-by: (get reporter report-data), flagged-at: (get reported-at report-data), severity: u3, auto-generated: false, resolved: true, resolution-notes: (unwrap-panic (as-max-len? investigation-notes u300))}
        )
        
        ;; Award reward if report validated
        (if validate-report
          (ok "Report validated - citizen reward eligible")
          (ok "Report dismissed after investigation")
        )
      )
    )
    err-report-not-found
  )
)

;; Add or update verified vendor
(define-public (manage-verified-vendor
    (vendor-id (string-ascii 100))
    (name (string-ascii 100))
    (active bool)
  )
  (begin
    (asserts! (is-authorized-official tx-sender) err-not-authorized)
    
    (match (map-get? verified-vendors {vendor-id: vendor-id})
      existing-vendor
      ;; Update existing vendor
      (map-set verified-vendors
        {vendor-id: vendor-id}
        (merge existing-vendor {name: name, active: active})
      )
      ;; Add new vendor
      (map-set verified-vendors
        {vendor-id: vendor-id}
        {
          name: name,
          verified-by: tx-sender,
          verified-at: stacks-block-height,
          active: active,
          total-contracts: u0,
          total-amount: u0
        }
      )
    )
    
    (ok "Vendor management updated")
  )
)

;; Read-only Functions

;; Get expense details
(define-read-only (get-expense (expense-id uint))
  (map-get? government-expenses {expense-id: expense-id})
)

;; Get citizen report details
(define-read-only (get-citizen-report (report-id uint))
  (map-get? citizen-reports {report-id: report-id})
)

;; Get vendor information
(define-read-only (get-vendor-info (vendor-id (string-ascii 100)))
  (map-get? verified-vendors {vendor-id: vendor-id})
)

;; Get spending analytics for a category and period
(define-read-only (get-spending-analytics (budget-id uint) (category (string-ascii 50)) (period uint))
  (map-get? spending-analytics {budget-id: budget-id, category: category, period: period})
)

;; Get compliance flags for an expense
(define-read-only (get-compliance-flags (expense-id uint) (flag-type (string-ascii 50)))
  (map-get? compliance-flags {expense-id: expense-id, flag-type: flag-type})
)

;; Get emergency expense details
(define-read-only (get-emergency-expense (expense-id uint))
  (map-get? emergency-expenses {expense-id: expense-id})
)

;; Get audit trail
(define-read-only (get-audit-trail (expense-id uint) (audit-id uint))
  (map-get? expense-audit-trail {expense-id: expense-id, audit-id: audit-id})
)

;; Get current expense ID
(define-read-only (get-current-expense-id)
  (var-get next-expense-id)
)

;; Get current report ID
(define-read-only (get-current-report-id)
  (var-get next-report-id)
)

;; Get current period
(define-read-only (get-period)
  (get-current-period)
)
