;; ===========================================
;; BUDGTRACK - BUDGET ALLOCATOR CONTRACT
;; ===========================================
;; A comprehensive budget management system for transparent government spending

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-invalid-budget (err u101))
(define-constant err-budget-not-found (err u102))
(define-constant err-insufficient-approvals (err u103))
(define-constant err-budget-already-active (err u104))
(define-constant err-invalid-category (err u105))
(define-constant err-budget-expired (err u106))
(define-constant err-invalid-amount (err u107))

;; Data Variables
(define-data-var next-budget-id uint u1)
(define-data-var min-approvals uint u3)
(define-data-var budget-review-period uint u30) ;; 30 blocks for review

;; Data Maps

;; Budget data structure
(define-map budgets
  { budget-id: uint }
  {
    title: (string-ascii 100),
    total-amount: uint,
    created-by: principal,
    created-at: uint,
    status: (string-ascii 20), ;; "proposed", "approved", "active", "completed", "cancelled"
    approval-count: uint,
    expires-at: uint,
    category-count: uint
  }
)

;; Budget category allocations
(define-map budget-categories
  { budget-id: uint, category: (string-ascii 50) }
  {
    allocated-amount: uint,
    spent-amount: uint,
    description: (string-ascii 200)
  }
)

;; Approval tracking
(define-map budget-approvals
  { budget-id: uint, approver: principal }
  {
    approved-at: uint,
    signature: (string-ascii 100)
  }
)

;; Authorized government officials
(define-map authorized-officials
  { official: principal }
  {
    role: (string-ascii 50),
    authorized-by: principal,
    authorized-at: uint,
    active: bool
  }
)

;; Budget amendments tracking
(define-map budget-amendments
  { budget-id: uint, amendment-id: uint }
  {
    amended-by: principal,
    amended-at: uint,
    category: (string-ascii 50),
    old-amount: uint,
    new-amount: uint,
    reason: (string-ascii 200)
  }
)

;; Valid spending categories
(define-map valid-categories
  { category: (string-ascii 50) }
  {
    active: bool,
    description: (string-ascii 100)
  }
)

;; Private Functions

;; Check if caller is authorized official
(define-private (is-authorized-official (caller principal))
  (match (map-get? authorized-officials {official: caller})
    auth-data (get active auth-data)
    false
  )
)

;; Check if category is valid
(define-private (is-valid-category (category (string-ascii 50)))
  (match (map-get? valid-categories {category: category})
    cat-data (get active cat-data)
    false
  )
)

;; Calculate total category allocation
(define-private (calculate-total-allocation (budget-id uint) (categories (list 20 {category: (string-ascii 50), amount: uint})))
  (fold + (map get-category-amount categories) u0)
)

(define-private (get-category-amount (cat-data {category: (string-ascii 50), amount: uint}))
  (get amount cat-data)
)

;; Validate budget proposal
(define-private (validate-budget-proposal (title (string-ascii 100)) (total-amount uint) (categories (list 20 {category: (string-ascii 50), amount: uint})))
  (and 
    (> (len title) u0)
    (> total-amount u0)
    (> (len categories) u0)
    (<= (len categories) u20)
    (is-eq (calculate-total-allocation u0 categories) total-amount)
  )
)

;; Public Functions

;; Initialize contract with default categories
(define-public (initialize-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    
    ;; Add default spending categories
    (map-set valid-categories {category: "infrastructure"} {active: true, description: "Roads, bridges, utilities"})
    (map-set valid-categories {category: "education"} {active: true, description: "Schools, libraries, research"})
    (map-set valid-categories {category: "healthcare"} {active: true, description: "Hospitals, clinics, public health"})
    (map-set valid-categories {category: "defense"} {active: true, description: "Military, police, security"})
    (map-set valid-categories {category: "environment"} {active: true, description: "Parks, conservation, cleanup"})
    (map-set valid-categories {category: "administration"} {active: true, description: "Government operations"})
    
    ;; Authorize contract owner as first official
    (map-set authorized-officials 
      {official: contract-owner} 
      {role: "admin", authorized-by: contract-owner, authorized-at: stacks-block-height, active: true}
    )
    
    (ok "Contract initialized successfully")
  )
)

;; Add authorized government official
(define-public (add-authorized-official (official principal) (role (string-ascii 50)))
  (begin
    (asserts! (is-authorized-official tx-sender) err-not-authorized)
    (map-set authorized-officials 
      {official: official} 
      {role: role, authorized-by: tx-sender, authorized-at: stacks-block-height, active: true}
    )
    (ok "Official authorized successfully")
  )
)

;; Remove authorized official
(define-public (remove-authorized-official (official principal))
  (begin
    (asserts! (is-authorized-official tx-sender) err-not-authorized)
    (map-set authorized-officials 
      {official: official} 
      {role: "", authorized-by: tx-sender, authorized-at: stacks-block-height, active: false}
    )
    (ok "Official authorization revoked")
  )
)

;; Create new budget proposal
(define-public (create-budget 
    (title (string-ascii 100))
    (total-amount uint)
    (categories (list 20 {category: (string-ascii 50), amount: uint, description: (string-ascii 200)}))
  )
  (let (
    (budget-id (var-get next-budget-id))
    (expires-at (+ stacks-block-height (var-get budget-review-period)))
  )
    (begin
      (asserts! (is-authorized-official tx-sender) err-not-authorized)
      (asserts! (validate-budget-proposal title total-amount (map extract-cat-amount categories)) err-invalid-budget)
      
      ;; Create budget record
      (map-set budgets
        {budget-id: budget-id}
        {
          title: title,
          total-amount: total-amount,
          created-by: tx-sender,
          created-at: stacks-block-height,
          status: "proposed",
          approval-count: u0,
          expires-at: expires-at,
          category-count: (len categories)
        }
      )
      
      ;; Add category allocations
      (fold add-budget-category-fold categories budget-id)
      
      ;; Increment budget ID counter
      (var-set next-budget-id (+ budget-id u1))
      
      (ok budget-id)
    )
  )
)

;; Helper functions for budget creation
(define-private (extract-cat-amount (cat-data {category: (string-ascii 50), amount: uint, description: (string-ascii 200)}))
  {category: (get category cat-data), amount: (get amount cat-data)}
)

;; Fold function to add budget categories
(define-private (add-budget-category-fold 
    (cat-data {category: (string-ascii 50), amount: uint, description: (string-ascii 200)}) 
    (budget-id uint))
  (begin
    (map-set budget-categories
      {budget-id: budget-id, category: (get category cat-data)}
      {
        allocated-amount: (get amount cat-data),
        spent-amount: u0,
        description: (get description cat-data)
      }
    )
    budget-id
  )
)

;; Approve budget proposal
(define-public (approve-budget (budget-id uint) (signature (string-ascii 100)))
  (match (map-get? budgets {budget-id: budget-id})
    budget-data
    (let (
      (current-approvals (get approval-count budget-data))
      (new-approval-count (+ current-approvals u1))
    )
      (begin
        (asserts! (is-authorized-official tx-sender) err-not-authorized)
        (asserts! (is-eq (get status budget-data) "proposed") err-budget-already-active)
        (asserts! (< stacks-block-height (get expires-at budget-data)) err-budget-expired)
        
        ;; Check if already approved by this official
        (asserts! (is-none (map-get? budget-approvals {budget-id: budget-id, approver: tx-sender})) err-not-authorized)
        
        ;; Record approval
        (map-set budget-approvals
          {budget-id: budget-id, approver: tx-sender}
          {approved-at: stacks-block-height, signature: signature}
        )
        
        ;; Update budget approval count
        (map-set budgets
          {budget-id: budget-id}
          (merge budget-data {approval-count: new-approval-count})
        )
        
        ;; Check if enough approvals to activate
        (if (>= new-approval-count (var-get min-approvals))
          (begin
            (map-set budgets
              {budget-id: budget-id}
              (merge budget-data {status: "approved", approval-count: new-approval-count})
            )
            (ok "Budget approved and activated")
          )
          (ok "Approval recorded, more approvals needed")
        )
      )
    )
    err-budget-not-found
  )
)

;; Activate approved budget for spending
(define-public (activate-budget (budget-id uint))
  (match (map-get? budgets {budget-id: budget-id})
    budget-data
    (begin
      (asserts! (is-authorized-official tx-sender) err-not-authorized)
      (asserts! (is-eq (get status budget-data) "approved") err-invalid-budget)
      (asserts! (>= (get approval-count budget-data) (var-get min-approvals)) err-insufficient-approvals)
      
      (map-set budgets
        {budget-id: budget-id}
        (merge budget-data {status: "active"})
      )
      
      (ok "Budget activated for spending")
    )
    err-budget-not-found
  )
)

;; Update spending amount for category (called by expense-tracker)
(define-public (update-category-spending (budget-id uint) (category (string-ascii 50)) (amount uint))
  (match (map-get? budget-categories {budget-id: budget-id, category: category})
    cat-data
    (let (
      (new-spent-amount (+ (get spent-amount cat-data) amount))
    )
      (begin
        ;; Only expense-tracker contract or authorized officials can update spending
        (asserts! (or (is-authorized-official tx-sender) (is-eq tx-sender (as-contract tx-sender))) err-not-authorized)
        (asserts! (<= new-spent-amount (get allocated-amount cat-data)) err-invalid-amount)
        
        (map-set budget-categories
          {budget-id: budget-id, category: category}
          (merge cat-data {spent-amount: new-spent-amount})
        )
        
        (ok new-spent-amount)
      )
    )
    err-invalid-category
  )
)

;; Create budget amendment
(define-public (create-amendment 
    (budget-id uint)
    (category (string-ascii 50))
    (new-amount uint)
    (reason (string-ascii 200))
  )
  (match (map-get? budgets {budget-id: budget-id})
    budget-data
    (match (map-get? budget-categories {budget-id: budget-id, category: category})
      cat-data
      (let (
        (amendment-id (+ budget-id (get category-count budget-data)))
        (old-amount (get allocated-amount cat-data))
      )
        (begin
          (asserts! (is-authorized-official tx-sender) err-not-authorized)
          (asserts! (or (is-eq (get status budget-data) "active") (is-eq (get status budget-data) "approved")) err-invalid-budget)
          (asserts! (> new-amount u0) err-invalid-amount)
          
          ;; Record amendment
          (map-set budget-amendments
            {budget-id: budget-id, amendment-id: amendment-id}
            {
              amended-by: tx-sender,
              amended-at: stacks-block-height,
              category: category,
              old-amount: old-amount,
              new-amount: new-amount,
              reason: reason
            }
          )
          
          ;; Update category allocation
          (map-set budget-categories
            {budget-id: budget-id, category: category}
            (merge cat-data {allocated-amount: new-amount})
          )
          
          (ok amendment-id)
        )
      )
      err-invalid-category
    )
    err-budget-not-found
  )
)

;; Read-only functions

;; Get budget details
(define-read-only (get-budget (budget-id uint))
  (map-get? budgets {budget-id: budget-id})
)

;; Get category allocation
(define-read-only (get-category-allocation (budget-id uint) (category (string-ascii 50)))
  (map-get? budget-categories {budget-id: budget-id, category: category})
)

;; Get budget approval status
(define-read-only (get-approval-status (budget-id uint) (approver principal))
  (map-get? budget-approvals {budget-id: budget-id, approver: approver})
)

;; Check if official is authorized
(define-read-only (get-official-status (official principal))
  (map-get? authorized-officials {official: official})
)

;; Get current budget ID
(define-read-only (get-current-budget-id)
  (var-get next-budget-id)
)

;; Get minimum approvals required
(define-read-only (get-min-approvals)
  (var-get min-approvals)
)

;; Get valid categories
(define-read-only (get-category-info (category (string-ascii 50)))
  (map-get? valid-categories {category: category})
)

;; Get budget amendment details
(define-read-only (get-amendment (budget-id uint) (amendment-id uint))
  (map-get? budget-amendments {budget-id: budget-id, amendment-id: amendment-id})
)
