;; Maker Project Collaboration Platform
;; Facilitates collaboration between makers on projects requiring multiple skills or shared resources

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-invalid-status (err u204))
(define-constant err-invalid-amount (err u205))
(define-constant err-insufficient-funds (err u206))
(define-constant err-project-not-active (err u207))
(define-constant err-already-member (err u208))
(define-constant err-not-member (err u209))
(define-constant err-invalid-percentage (err u210))

;; Data Variables
(define-data-var next-project-id uint u1)
(define-data-var next-milestone-id uint u1)
(define-data-var next-mentorship-id uint u1)
(define-data-var platform-fee-percentage uint u5) ;; 5% platform fee

;; Project status constants
(define-constant status-proposed u1)
(define-constant status-active u2)
(define-constant status-completed u3)
(define-constant status-cancelled u4)

;; Member role constants
(define-constant role-creator u1)
(define-constant role-contributor u2)
(define-constant role-mentor u3)

;; Data Maps

;; Project registry
(define-map projects
    { project-id: uint }
    {
        title: (string-ascii 100),
        description: (string-ascii 500),
        creator: principal,
        status: uint,
        total-funding: uint,
        funding-goal: uint,
        created-at: uint,
        completed-at: (optional uint),
        ip-agreement: (string-ascii 200),
        revenue-pool: uint
    }
)

;; Project team members
(define-map project-members
    { project-id: uint, member: principal }
    {
        role: uint,
        revenue-share: uint, ;; percentage * 100 (e.g., 2500 = 25%)
        contribution-hours: uint,
        joined-at: uint,
        active: bool
    }
)

;; Project milestones
(define-map milestones
    { milestone-id: uint }
    {
        project-id: uint,
        title: (string-ascii 100),
        description: (string-ascii 300),
        payment-amount: uint,
        completed: bool,
        completed-at: (optional uint),
        verified-by: (optional principal)
    }
)

;; Mentorship programs
(define-map mentorships
    { mentorship-id: uint }
    {
        mentor: principal,
        mentee: principal,
        project-id: (optional uint),
        skill-area: (string-ascii 100),
        start-date: uint,
        end-date: (optional uint),
        status: bool,
        sessions-completed: uint
    }
)

;; Skill registry for members
(define-map member-skills
    { member: principal, skill: (string-ascii 50) }
    { proficiency-level: uint, verified: bool }
)

;; Project resource allocation
(define-map resource-allocations
    { project-id: uint, resource-type: (string-ascii 50) }
    { allocated-hours: uint, used-hours: uint, cost: uint }
)

;; Revenue distribution tracking
(define-map revenue-claims
    { project-id: uint, member: principal }
    { total-claimed: uint, last-claim: uint }
)

;; Read-only functions

(define-read-only (get-project (project-id uint))
    (map-get? projects { project-id: project-id })
)

(define-read-only (get-project-member (project-id uint) (member principal))
    (map-get? project-members { project-id: project-id, member: member })
)

(define-read-only (get-milestone (milestone-id uint))
    (map-get? milestones { milestone-id: milestone-id })
)

(define-read-only (get-mentorship (mentorship-id uint))
    (map-get? mentorships { mentorship-id: mentorship-id })
)

(define-read-only (get-member-skill (member principal) (skill (string-ascii 50)))
    (map-get? member-skills { member: member, skill: skill })
)

(define-read-only (get-resource-allocation (project-id uint) (resource-type (string-ascii 50)))
    (map-get? resource-allocations { project-id: project-id, resource-type: resource-type })
)

(define-read-only (get-revenue-claim (project-id uint) (member principal))
    (map-get? revenue-claims { project-id: project-id, member: member })
)

(define-read-only (calculate-member-share (project-id uint) (member principal))
    (let
        (
            (project-info (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
            (member-info (unwrap! (map-get? project-members { project-id: project-id, member: member }) err-not-member))
            (revenue-pool (get revenue-pool project-info))
            (share-percentage (get revenue-share member-info))
        )
        (ok (/ (* revenue-pool share-percentage) u10000))
    )
)

(define-read-only (get-next-project-id)
    (ok (var-get next-project-id))
)

;; Public functions

;; Create new project proposal
(define-public (create-project (title (string-ascii 100)) (description (string-ascii 500)) 
                              (funding-goal uint) (ip-agreement (string-ascii 200)))
    (let
        (
            (project-id (var-get next-project-id))
        )
        (asserts! (> funding-goal u0) err-invalid-amount)
        
        (map-set projects
            { project-id: project-id }
            {
                title: title,
                description: description,
                creator: tx-sender,
                status: status-proposed,
                total-funding: u0,
                funding-goal: funding-goal,
                created-at: stacks-block-height,
                completed-at: none,
                ip-agreement: ip-agreement,
                revenue-pool: u0
            }
        )
        
        ;; Add creator as first member with 40% default share
        (map-set project-members
            { project-id: project-id, member: tx-sender }
            {
                role: role-creator,
                revenue-share: u4000, ;; 40%
                contribution-hours: u0,
                joined-at: stacks-block-height,
                active: true
            }
        )
        
        (var-set next-project-id (+ project-id u1))
        (ok project-id)
    )
)

;; Add team member to project
(define-public (add-team-member (project-id uint) (member principal) (role uint) (revenue-share uint))
    (let
        (
            (project-info (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get creator project-info)) err-unauthorized)
        (asserts! (<= revenue-share u10000) err-invalid-percentage)
        (asserts! (is-none (map-get? project-members { project-id: project-id, member: member })) err-already-member)
        
        (map-set project-members
            { project-id: project-id, member: member }
            {
                role: role,
                revenue-share: revenue-share,
                contribution-hours: u0,
                joined-at: stacks-block-height,
                active: true
            }
        )
        (ok true)
    )
)

;; Update member contribution hours
(define-public (log-contribution-hours (project-id uint) (hours uint))
    (let
        (
            (member-info (unwrap! (map-get? project-members { project-id: project-id, member: tx-sender }) err-not-member))
        )
        (asserts! (get active member-info) err-unauthorized)
        
        (map-set project-members
            { project-id: project-id, member: tx-sender }
            (merge member-info { contribution-hours: (+ (get contribution-hours member-info) hours) })
        )
        (ok true)
    )
)

;; Create project milestone
(define-public (create-milestone (project-id uint) (title (string-ascii 100)) 
                                (description (string-ascii 300)) (payment-amount uint))
    (let
        (
            (milestone-id (var-get next-milestone-id))
            (project-info (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get creator project-info)) err-unauthorized)
        (asserts! (> payment-amount u0) err-invalid-amount)
        
        (map-set milestones
            { milestone-id: milestone-id }
            {
                project-id: project-id,
                title: title,
                description: description,
                payment-amount: payment-amount,
                completed: false,
                completed-at: none,
                verified-by: none
            }
        )
        
        (var-set next-milestone-id (+ milestone-id u1))
        (ok milestone-id)
    )
)

;; Complete milestone
(define-public (complete-milestone (milestone-id uint))
    (let
        (
            (milestone-info (unwrap! (map-get? milestones { milestone-id: milestone-id }) err-not-found))
            (project-info (unwrap! (map-get? projects { project-id: (get project-id milestone-info) }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get creator project-info)) err-unauthorized)
        (asserts! (not (get completed milestone-info)) err-invalid-status)
        
        (map-set milestones
            { milestone-id: milestone-id }
            (merge milestone-info 
                {
                    completed: true,
                    completed-at: (some stacks-block-height),
                    verified-by: (some tx-sender)
                }
            )
        )
        (ok true)
    )
)

;; Allocate resources to project
(define-public (allocate-resource (project-id uint) (resource-type (string-ascii 50)) 
                                 (hours uint) (cost uint))
    (let
        (
            (project-info (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get creator project-info)) err-unauthorized)
        
        (map-set resource-allocations
            { project-id: project-id, resource-type: resource-type }
            { allocated-hours: hours, used-hours: u0, cost: cost }
        )
        (ok true)
    )
)

;; Update resource usage
(define-public (update-resource-usage (project-id uint) (resource-type (string-ascii 50)) (hours-used uint))
    (let
        (
            (resource-info (unwrap! (map-get? resource-allocations { project-id: project-id, resource-type: resource-type }) err-not-found))
            (member-info (unwrap! (map-get? project-members { project-id: project-id, member: tx-sender }) err-not-member))
        )
        (asserts! (get active member-info) err-unauthorized)
        (asserts! (<= (+ (get used-hours resource-info) hours-used) (get allocated-hours resource-info)) err-invalid-amount)
        
        (map-set resource-allocations
            { project-id: project-id, resource-type: resource-type }
            (merge resource-info { used-hours: (+ (get used-hours resource-info) hours-used) })
        )
        (ok true)
    )
)

;; Add revenue to project pool
(define-public (add-revenue (project-id uint) (amount uint))
    (let
        (
            (project-info (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
        )
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (is-eq (get status project-info) status-active) err-project-not-active)
        
        (map-set projects
            { project-id: project-id }
            (merge project-info { revenue-pool: (+ (get revenue-pool project-info) amount) })
        )
        (ok true)
    )
)

;; Claim revenue share
(define-public (claim-revenue-share (project-id uint))
    (let
        (
            (member-share (unwrap! (calculate-member-share project-id tx-sender) err-not-member))
            (claim-record (default-to 
                { total-claimed: u0, last-claim: u0 }
                (map-get? revenue-claims { project-id: project-id, member: tx-sender })
            ))
            (claimable-amount (- member-share (get total-claimed claim-record)))
        )
        (asserts! (> claimable-amount u0) err-insufficient-funds)
        
        (map-set revenue-claims
            { project-id: project-id, member: tx-sender }
            {
                total-claimed: (+ (get total-claimed claim-record) claimable-amount),
                last-claim: stacks-block-height
            }
        )
        (ok claimable-amount)
    )
)

;; Create mentorship relationship
(define-public (create-mentorship (mentee principal) (skill-area (string-ascii 100)) (project-id-opt (optional uint)))
    (let
        (
            (mentorship-id (var-get next-mentorship-id))
        )
        (map-set mentorships
            { mentorship-id: mentorship-id }
            {
                mentor: tx-sender,
                mentee: mentee,
                project-id: project-id-opt,
                skill-area: skill-area,
                start-date: stacks-block-height,
                end-date: none,
                status: true,
                sessions-completed: u0
            }
        )
        
        (var-set next-mentorship-id (+ mentorship-id u1))
        (ok mentorship-id)
    )
)

;; Log mentorship session
(define-public (log-mentorship-session (mentorship-id uint))
    (let
        (
            (mentorship-info (unwrap! (map-get? mentorships { mentorship-id: mentorship-id }) err-not-found))
        )
        (asserts! (or (is-eq tx-sender (get mentor mentorship-info)) 
                     (is-eq tx-sender (get mentee mentorship-info))) err-unauthorized)
        
        (map-set mentorships
            { mentorship-id: mentorship-id }
            (merge mentorship-info { sessions-completed: (+ (get sessions-completed mentorship-info) u1) })
        )
        (ok true)
    )
)

;; Register skill for member
(define-public (register-skill (skill (string-ascii 50)) (proficiency-level uint))
    (begin
        (asserts! (<= proficiency-level u10) err-invalid-amount)
        
        (map-set member-skills
            { member: tx-sender, skill: skill }
            { proficiency-level: proficiency-level, verified: false }
        )
        (ok true)
    )
)

;; Verify member skill (by project creator or mentor)
(define-public (verify-skill (member principal) (skill (string-ascii 50)))
    (let
        (
            (skill-info (unwrap! (map-get? member-skills { member: member, skill: skill }) err-not-found))
        )
        (map-set member-skills
            { member: member, skill: skill }
            (merge skill-info { verified: true })
        )
        (ok true)
    )
)

;; Update project status
(define-public (update-project-status (project-id uint) (new-status uint))
    (let
        (
            (project-info (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get creator project-info)) err-unauthorized)
        
        (map-set projects
            { project-id: project-id }
            (merge project-info 
                {
                    status: new-status,
                    completed-at: (if (is-eq new-status status-completed) (some stacks-block-height) none)
                }
            )
        )
        (ok true)
    )
)

;; Remove team member
(define-public (remove-team-member (project-id uint) (member principal))
    (let
        (
            (project-info (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
            (member-info (unwrap! (map-get? project-members { project-id: project-id, member: member }) err-not-member))
        )
        (asserts! (is-eq tx-sender (get creator project-info)) err-unauthorized)
        
        (map-set project-members
            { project-id: project-id, member: member }
            (merge member-info { active: false })
        )
        (ok true)
    )
)

