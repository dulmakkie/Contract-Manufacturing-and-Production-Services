;; Intellectual Property Protection Contract
;; Manages confidentiality, access control, and IP rights protection

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-IP-NOT-FOUND (err u401))
(define-constant ERR-ACCESS-DENIED (err u402))
(define-constant ERR-INVALID-HASH (err u403))
(define-constant ERR-LICENSE-EXPIRED (err u404))
(define-constant ERR-CONFIDENTIALITY-BREACH (err u405))
(define-constant ERR-INVALID-PERMISSION (err u406))

;; Access levels
(define-constant ACCESS-LEVEL-NONE u0)
(define-constant ACCESS-LEVEL-READ u1)
(define-constant ACCESS-LEVEL-WRITE u2)
(define-constant ACCESS-LEVEL-ADMIN u3)

;; Data Variables
(define-data-var next-ip-id uint u1)
(define-data-var next-license-id uint u1)
(define-data-var next-audit-id uint u1)
(define-data-var total-ip-assets uint u0)

;; Data Maps
(define-map intellectual-property
  { ip-id: uint }
  {
    ip-name: (string-ascii 64),
    ip-type: (string-ascii 32),
    owner: principal,
    description: (string-ascii 256),
    ip-hash: (buff 32),
    confidentiality-level: (string-ascii 20),
    creation-date: uint,
    last-modified: uint,
    status: (string-ascii 20)
  }
)

(define-map access-permissions
  { ip-id: uint, user: principal }
  {
    access-level: uint,
    granted-by: principal,
    granted-date: uint,
    expiry-date: uint,
    purpose: (string-ascii 128),
    nda-signed: bool
  }
)

(define-map confidentiality-agreements
  { user: principal, ip-owner: principal }
  {
    agreement-type: (string-ascii 32),
    signed-date: uint,
    expiry-date: uint,
    terms-hash: (buff 32),
    status: (string-ascii 20),
    violations: uint
  }
)

(define-map ip-licenses
  { license-id: uint }
  {
    ip-id: uint,
    licensee: principal,
    licensor: principal,
    license-type: (string-ascii 32),
    royalty-rate: uint,
    start-date: uint,
    end-date: uint,
    terms-hash: (buff 32),
    status: (string-ascii 20)
  }
)

(define-map audit-trail
  { audit-id: uint }
  {
    ip-id: uint,
    user: principal,
    action: (string-ascii 32),
    timestamp: uint,
    ip-address: (string-ascii 45),
    details: (string-ascii 256),
    risk-level: (string-ascii 20)
  }
)

(define-map ip-usage-tracking
  { ip-id: uint, user: principal }
  {
    total-accesses: uint,
    last-access: uint,
    download-count: uint,
    modification-count: uint,
    sharing-count: uint
  }
)

(define-map confidentiality-violations
  { violation-id: uint }
  {
    ip-id: uint,
    violator: principal,
    violation-type: (string-ascii 64),
    severity: (string-ascii 20),
    reported-by: principal,
    report-date: uint,
    investigation-status: (string-ascii 20),
    resolution: (string-ascii 256)
  }
)

;; Read-only functions

(define-read-only (get-ip-details (ip-id uint))
  (map-get? intellectual-property { ip-id: ip-id })
)

(define-read-only (get-access-permission (ip-id uint) (user principal))
  (map-get? access-permissions { ip-id: ip-id, user: user })
)

(define-read-only (get-confidentiality-agreement (user principal) (ip-owner principal))
  (map-get? confidentiality-agreements { user: user, ip-owner: ip-owner })
)

(define-read-only (get-license-details (license-id uint))
  (map-get? ip-licenses { license-id: license-id })
)

(define-read-only (get-audit-record (audit-id uint))
  (map-get? audit-trail { audit-id: audit-id })
)

(define-read-only (check-access-authorization (ip-id uint) (user principal) (required-level uint))
  (let ((permission (map-get? access-permissions { ip-id: ip-id, user: user })))
    (match permission
      perm
        (and
          (>= (get access-level perm) required-level)
          (> (get expiry-date perm) block-height)
          (get nda-signed perm)
        )
      false
    )
  )
)

(define-read-only (get-ip-usage-stats (ip-id uint) (user principal))
  (map-get? ip-usage-tracking { ip-id: ip-id, user: user })
)

(define-read-only (verify-ip-integrity (ip-id uint) (provided-hash (buff 32)))
  (let ((ip-data (map-get? intellectual-property { ip-id: ip-id })))
    (match ip-data
      data (is-eq (get ip-hash data) provided-hash)
      false
    )
  )
)

;; Public functions

(define-public (register-intellectual-property (ip-name (string-ascii 64)) (ip-type (string-ascii 32)) (description (string-ascii 256)) (ip-hash (buff 32)) (confidentiality-level (string-ascii 20)))
  (let ((current-ip-id (var-get next-ip-id)))

    ;; Validate inputs
    (asserts! (> (len ip-name) u0) ERR-INVALID-HASH)
    (asserts! (> (len ip-hash) u0) ERR-INVALID-HASH)

    ;; Register IP asset
    (map-set intellectual-property
      { ip-id: current-ip-id }
      {
        ip-name: ip-name,
        ip-type: ip-type,
        owner: tx-sender,
        description: description,
        ip-hash: ip-hash,
        confidentiality-level: confidentiality-level,
        creation-date: block-height,
        last-modified: block-height,
        status: "active"
      }
    )

    ;; Grant full access to owner
    (map-set access-permissions
      { ip-id: current-ip-id, user: tx-sender }
      {
        access-level: ACCESS-LEVEL-ADMIN,
        granted-by: tx-sender,
        granted-date: block-height,
        expiry-date: (+ block-height u525600), ;; ~1 year
        purpose: "IP Owner",
        nda-signed: true
      }
    )

    ;; Log creation in audit trail
    (log-audit-event current-ip-id tx-sender "IP_REGISTERED" "New IP asset registered")

    (var-set next-ip-id (+ current-ip-id u1))
    (var-set total-ip-assets (+ (var-get total-ip-assets) u1))

    (ok current-ip-id)
  )
)

(define-public (grant-access-permission (ip-id uint) (user principal) (access-level uint) (duration-blocks uint) (purpose (string-ascii 128)))
  (let ((ip-data (unwrap! (map-get? intellectual-property { ip-id: ip-id }) ERR-IP-NOT-FOUND)))

    ;; Only IP owner can grant permissions
    (asserts! (is-eq tx-sender (get owner ip-data)) ERR-NOT-AUTHORIZED)
    (asserts! (<= access-level ACCESS-LEVEL-ADMIN) ERR-INVALID-PERMISSION)

    ;; Check if user has signed NDA
    (let ((nda-status (check-nda-status user tx-sender)))
      (asserts! nda-status ERR-ACCESS-DENIED)

      ;; Grant access permission
      (map-set access-permissions
        { ip-id: ip-id, user: user }
        {
          access-level: access-level,
          granted-by: tx-sender,
          granted-date: block-height,
          expiry-date: (+ block-height duration-blocks),
          purpose: purpose,
          nda-signed: true
        }
      )

      ;; Log permission grant
      (log-audit-event ip-id tx-sender "ACCESS_GRANTED" purpose)

      (ok true)
    )
  )
)

(define-public (sign-confidentiality-agreement (ip-owner principal) (agreement-type (string-ascii 32)) (duration-blocks uint) (terms-hash (buff 32)))
  (begin
    ;; Create confidentiality agreement
    (map-set confidentiality-agreements
      { user: tx-sender, ip-owner: ip-owner }
      {
        agreement-type: agreement-type,
        signed-date: block-height,
        expiry-date: (+ block-height duration-blocks),
        terms-hash: terms-hash,
        status: "active",
        violations: u0
      }
    )

    (ok true)
  )
)

(define-public (create-ip-license (ip-id uint) (licensee principal) (license-type (string-ascii 32)) (royalty-rate uint) (duration-blocks uint) (terms-hash (buff 32)))
  (let ((current-license-id (var-get next-license-id))
        (ip-data (unwrap! (map-get? intellectual-property { ip-id: ip-id }) ERR-IP-NOT-FOUND)))

    ;; Only IP owner can create licenses
    (asserts! (is-eq tx-sender (get owner ip-data)) ERR-NOT-AUTHORIZED)
    (asserts! (<= royalty-rate u100) ERR-INVALID-PERMISSION)

    ;; Create license
    (map-set ip-licenses
      { license-id: current-license-id }
      {
        ip-id: ip-id,
        licensee: licensee,
        licensor: tx-sender,
        license-type: license-type,
        royalty-rate: royalty-rate,
        start-date: block-height,
        end-date: (+ block-height duration-blocks),
        terms-hash: terms-hash,
        status: "active"
      }
    )

    ;; Log license creation
    (log-audit-event ip-id tx-sender "LICENSE_CREATED" license-type)

    (var-set next-license-id (+ current-license-id u1))
    (ok current-license-id)
  )
)

(define-public (access-ip-asset (ip-id uint) (action (string-ascii 32)))
  (let ((ip-data (unwrap! (map-get? intellectual-property { ip-id: ip-id }) ERR-IP-NOT-FOUND)))

    ;; Check access authorization
    (asserts! (check-access-authorization ip-id tx-sender ACCESS-LEVEL-READ) ERR-ACCESS-DENIED)

    ;; Update usage tracking
    (update-usage-tracking ip-id tx-sender action)

    ;; Log access in audit trail
    (log-audit-event ip-id tx-sender action "IP asset accessed")

    (ok true)
  )
)

(define-public (report-confidentiality-violation (ip-id uint) (violator principal) (violation-type (string-ascii 64)) (severity (string-ascii 20)))
  (let ((current-violation-id (var-get next-audit-id))) ;; Reusing counter

    ;; Verify reporter has access to the IP
    (asserts! (check-access-authorization ip-id tx-sender ACCESS-LEVEL-READ) ERR-ACCESS-DENIED)

    ;; Record violation
    (map-set confidentiality-violations
      { violation-id: current-violation-id }
      {
        ip-id: ip-id,
        violator: violator,
        violation-type: violation-type,
        severity: severity,
        reported-by: tx-sender,
        report-date: block-height,
        investigation-status: "pending",
        resolution: ""
      }
    )

    ;; Update violator's NDA record
    (update-nda-violations violator ip-id)

    ;; Log violation report
    (log-audit-event ip-id tx-sender "VIOLATION_REPORTED" violation-type)

    (ok current-violation-id)
  )
)

(define-public (revoke-access-permission (ip-id uint) (user principal))
  (let ((ip-data (unwrap! (map-get? intellectual-property { ip-id: ip-id }) ERR-IP-NOT-FOUND)))

    ;; Only IP owner can revoke permissions
    (asserts! (is-eq tx-sender (get owner ip-data)) ERR-NOT-AUTHORIZED)

    ;; Revoke access by setting expiry to current block
    (let ((current-permission (unwrap! (map-get? access-permissions { ip-id: ip-id, user: user }) ERR-ACCESS-DENIED)))
      (map-set access-permissions
        { ip-id: ip-id, user: user }
        (merge current-permission { expiry-date: block-height })
      )
    )

    ;; Log access revocation
    (log-audit-event ip-id tx-sender "ACCESS_REVOKED" "Permission revoked")

    (ok true)
  )
)

;; Private functions

(define-private (log-audit-event (ip-id uint) (user principal) (action (string-ascii 32)) (details (string-ascii 256)))
  (let ((current-audit-id (var-get next-audit-id)))
    (map-set audit-trail
      { audit-id: current-audit-id }
      {
        ip-id: ip-id,
        user: user,
        action: action,
        timestamp: block-height,
        ip-address: "0.0.0.0", ;; Placeholder
        details: details,
        risk-level: "low"
      }
    )
    (var-set next-audit-id (+ current-audit-id u1))
  )
)

(define-private (check-nda-status (user principal) (ip-owner principal))
  (let ((nda (map-get? confidentiality-agreements { user: user, ip-owner: ip-owner })))
    (match nda
      agreement
        (and
          (is-eq (get status agreement) "active")
          (> (get expiry-date agreement) block-height)
        )
      false
    )
  )
)

(define-private (update-usage-tracking (ip-id uint) (user principal) (action (string-ascii 32)))
  (let ((current-usage (default-to
                         { total-accesses: u0, last-access: u0, download-count: u0, modification-count: u0, sharing-count: u0 }
                         (map-get? ip-usage-tracking { ip-id: ip-id, user: user }))))

    (map-set ip-usage-tracking
      { ip-id: ip-id, user: user }
      {
        total-accesses: (+ (get total-accesses current-usage) u1),
        last-access: block-height,
        download-count: (if (is-eq action "DOWNLOAD") (+ (get download-count current-usage) u1) (get download-count current-usage)),
        modification-count: (if (is-eq action "MODIFY") (+ (get modification-count current-usage) u1) (get modification-count current-usage)),
        sharing-count: (if (is-eq action "SHARE") (+ (get sharing-count current-usage) u1) (get sharing-count current-usage))
      }
    )
  )
)

(define-private (update-nda-violations (violator principal) (ip-id uint))
  (let ((ip-data (unwrap-panic (map-get? intellectual-property { ip-id: ip-id })))
        (ip-owner (get owner ip-data))
        (current-nda (unwrap-panic (map-get? confidentiality-agreements { user: violator, ip-owner: ip-owner }))))

    (map-set confidentiality-agreements
      { user: violator, ip-owner: ip-owner }
      (merge current-nda { violations: (+ (get violations current-nda) u1) })
    )
  )
)
