;; Equipment Access and Training Manager
;; Manages equipment reservations, safety training requirements, and skill verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-time (err u104))
(define-constant err-equipment-unavailable (err u105))
(define-constant err-insufficient-certification (err u106))
(define-constant err-expired-certification (err u107))
(define-constant err-reservation-conflict (err u108))

;; Data Variables
(define-data-var next-equipment-id uint u1)
(define-data-var next-reservation-id uint u1)
(define-data-var next-certification-id uint u1)
(define-data-var next-incident-id uint u1)

;; Equipment certification levels
(define-constant level-basic u1)
(define-constant level-intermediate u2)
(define-constant level-advanced u3)
(define-constant level-expert u4)

;; Equipment status
(define-constant status-available u1)
(define-constant status-reserved u2)
(define-constant status-maintenance u3)
(define-constant status-retired u4)

;; Data Maps

;; Equipment registry
(define-map equipment
    { equipment-id: uint }
    {
        name: (string-ascii 100),
        description: (string-ascii 500),
        required-cert-level: uint,
        hourly-cost: uint,
        status: uint,
        location: (string-ascii 100),
        maintenance-due: uint,
        total-usage-hours: uint,
        owner: principal
    }
)

;; User certifications
(define-map certifications
    { certification-id: uint }
    {
        user: principal,
        equipment-id: uint,
        cert-level: uint,
        issued-at: uint,
        expires-at: uint,
        instructor: principal,
        hours-practiced: uint,
        status: bool
    }
)

;; Equipment reservations
(define-map reservations
    { reservation-id: uint }
    {
        equipment-id: uint,
        user: principal,
        start-time: uint,
        end-time: uint,
        actual-start: (optional uint),
        actual-end: (optional uint),
        cost-paid: uint,
        status: (string-ascii 20),
        notes: (string-ascii 200)
    }
)

;; Safety incidents
(define-map incidents
    { incident-id: uint }
    {
        equipment-id: uint,
        reporter: principal,
        severity: uint,
        description: (string-ascii 500),
        timestamp: uint,
        resolved: bool,
        resolution-notes: (optional (string-ascii 500))
    }
)

;; User certification lookup
(define-map user-certifications
    { user: principal, equipment-id: uint }
    { certification-id: uint, cert-level: uint }
)

;; Equipment availability tracking
(define-map equipment-schedule
    { equipment-id: uint, time-slot: uint }
    { reservation-id: uint, user: principal }
)

;; Read-only functions

(define-read-only (get-equipment (equipment-id uint))
    (map-get? equipment { equipment-id: equipment-id })
)

(define-read-only (get-certification (certification-id uint))
    (map-get? certifications { certification-id: certification-id })
)

(define-read-only (get-reservation (reservation-id uint))
    (map-get? reservations { reservation-id: reservation-id })
)

(define-read-only (get-incident (incident-id uint))
    (map-get? incidents { incident-id: incident-id })
)

(define-read-only (get-user-cert-level (user principal) (equipment-id uint))
    (match (map-get? user-certifications { user: user, equipment-id: equipment-id })
        cert-info (ok (get cert-level cert-info))
        (ok u0)
    )
)

(define-read-only (check-availability (equipment-id uint) (time-slot uint))
    (is-none (map-get? equipment-schedule { equipment-id: equipment-id, time-slot: time-slot }))
)

(define-read-only (get-next-equipment-id)
    (ok (var-get next-equipment-id))
)

(define-read-only (get-next-reservation-id)
    (ok (var-get next-reservation-id))
)

;; Public functions

;; Register new equipment
(define-public (register-equipment (name (string-ascii 100)) (description (string-ascii 500)) 
                                   (required-cert-level uint) (hourly-cost uint) (location (string-ascii 100)))
    (let
        (
            (equipment-id (var-get next-equipment-id))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (or (is-eq required-cert-level level-basic)
                     (is-eq required-cert-level level-intermediate)
                     (is-eq required-cert-level level-advanced)
                     (is-eq required-cert-level level-expert)) err-invalid-time)
        
        (map-set equipment
            { equipment-id: equipment-id }
            {
                name: name,
                description: description,
                required-cert-level: required-cert-level,
                hourly-cost: hourly-cost,
                status: status-available,
                location: location,
                maintenance-due: (+ stacks-block-height u52560), ;; ~1 year in blocks
                total-usage-hours: u0,
                owner: tx-sender
            }
        )
        (var-set next-equipment-id (+ equipment-id u1))
        (ok equipment-id)
    )
)

;; Issue certification to user
(define-public (issue-certification (user principal) (equipment-id uint) (cert-level uint) (valid-duration uint))
    (let
        (
            (certification-id (var-get next-certification-id))
            (equipment-info (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= cert-level level-expert) err-invalid-time)
        
        (map-set certifications
            { certification-id: certification-id }
            {
                user: user,
                equipment-id: equipment-id,
                cert-level: cert-level,
                issued-at: stacks-block-height,
                expires-at: (+ stacks-block-height valid-duration),
                instructor: tx-sender,
                hours-practiced: u0,
                status: true
            }
        )
        
        (map-set user-certifications
            { user: user, equipment-id: equipment-id }
            { certification-id: certification-id, cert-level: cert-level }
        )
        
        (var-set next-certification-id (+ certification-id u1))
        (ok certification-id)
    )
)

;; Reserve equipment
(define-public (reserve-equipment (equipment-id uint) (start-time uint) (end-time uint) (payment uint))
    (let
        (
            (reservation-id (var-get next-reservation-id))
            (equipment-info (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
            (user-cert (unwrap! (map-get? user-certifications { user: tx-sender, equipment-id: equipment-id }) err-insufficient-certification))
        )
        (asserts! (< start-time end-time) err-invalid-time)
        (asserts! (>= (get cert-level user-cert) (get required-cert-level equipment-info)) err-insufficient-certification)
        (asserts! (is-eq (get status equipment-info) status-available) err-equipment-unavailable)
        (asserts! (check-availability equipment-id start-time) err-reservation-conflict)
        
        (map-set reservations
            { reservation-id: reservation-id }
            {
                equipment-id: equipment-id,
                user: tx-sender,
                start-time: start-time,
                end-time: end-time,
                actual-start: none,
                actual-end: none,
                cost-paid: payment,
                status: "confirmed",
                notes: ""
            }
        )
        
        (map-set equipment-schedule
            { equipment-id: equipment-id, time-slot: start-time }
            { reservation-id: reservation-id, user: tx-sender }
        )
        
        (var-set next-reservation-id (+ reservation-id u1))
        (ok reservation-id)
    )
)

;; Start using equipment
(define-public (start-equipment-use (reservation-id uint))
    (let
        (
            (reservation (unwrap! (map-get? reservations { reservation-id: reservation-id }) err-not-found))
        )
        (asserts! (is-eq (get user reservation) tx-sender) err-unauthorized)
        (asserts! (>= stacks-block-height (get start-time reservation)) err-invalid-time)
        
        (map-set reservations
            { reservation-id: reservation-id }
            (merge reservation { actual-start: (some stacks-block-height), status: "in-use" })
        )
        (ok true)
    )
)

;; End equipment use
(define-public (end-equipment-use (reservation-id uint))
    (let
        (
            (reservation (unwrap! (map-get? reservations { reservation-id: reservation-id }) err-not-found))
            (equipment-info (unwrap! (map-get? equipment { equipment-id: (get equipment-id reservation) }) err-not-found))
            (usage-duration (- stacks-block-height (unwrap! (get actual-start reservation) err-invalid-time)))
        )
        (asserts! (is-eq (get user reservation) tx-sender) err-unauthorized)
        
        (map-set reservations
            { reservation-id: reservation-id }
            (merge reservation { actual-end: (some stacks-block-height), status: "completed" })
        )
        
        (map-set equipment
            { equipment-id: (get equipment-id reservation) }
            (merge equipment-info { total-usage-hours: (+ (get total-usage-hours equipment-info) usage-duration) })
        )
        (ok true)
    )
)

;; Report safety incident
(define-public (report-incident (equipment-id uint) (severity uint) (description (string-ascii 500)))
    (let
        (
            (incident-id (var-get next-incident-id))
            (equipment-info (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
        )
        (asserts! (<= severity u5) err-invalid-time)
        
        (map-set incidents
            { incident-id: incident-id }
            {
                equipment-id: equipment-id,
                reporter: tx-sender,
                severity: severity,
                description: description,
                timestamp: stacks-block-height,
                resolved: false,
                resolution-notes: none
            }
        )
        
        ;; If severity is high, mark equipment for maintenance
        (if (>= severity u3)
            (map-set equipment
                { equipment-id: equipment-id }
                (merge (unwrap-panic (map-get? equipment { equipment-id: equipment-id }))
                       { status: status-maintenance })
            )
            true
        )
        
        (var-set next-incident-id (+ incident-id u1))
        (ok incident-id)
    )
)

;; Resolve incident
(define-public (resolve-incident (incident-id uint) (resolution-notes (string-ascii 500)))
    (let
        (
            (incident (unwrap! (map-get? incidents { incident-id: incident-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set incidents
            { incident-id: incident-id }
            (merge incident { resolved: true, resolution-notes: (some resolution-notes) })
        )
        (ok true)
    )
)

;; Update equipment status
(define-public (update-equipment-status (equipment-id uint) (new-status uint))
    (let
        (
            (equipment-info (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set equipment
            { equipment-id: equipment-id }
            (merge equipment-info { status: new-status })
        )
        (ok true)
    )
)

;; Update certification hours
(define-public (update-practice-hours (certification-id uint) (additional-hours uint))
    (let
        (
            (cert (unwrap! (map-get? certifications { certification-id: certification-id }) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get user cert))) err-unauthorized)
        
        (map-set certifications
            { certification-id: certification-id }
            (merge cert { hours-practiced: (+ (get hours-practiced cert) additional-hours) })
        )
        (ok true)
    )
)

;; Cancel reservation
(define-public (cancel-reservation (reservation-id uint))
    (let
        (
            (reservation (unwrap! (map-get? reservations { reservation-id: reservation-id }) err-not-found))
        )
        (asserts! (is-eq (get user reservation) tx-sender) err-unauthorized)
        (asserts! (< stacks-block-height (get start-time reservation)) err-invalid-time)
        
        (map-set reservations
            { reservation-id: reservation-id }
            (merge reservation { status: "cancelled" })
        )
        
        (map-delete equipment-schedule
            { equipment-id: (get equipment-id reservation), time-slot: (get start-time reservation) }
        )
        (ok true)
    )
)

;; title: equipment-access-and-training-manager
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

