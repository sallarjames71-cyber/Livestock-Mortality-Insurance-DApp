;; title: livestock-health-oracle
;; version: 1.0.0
;; summary: IoT-enabled livestock health monitoring oracle for insurance purposes
;; description: Integration with IoT health monitoring devices for cattle, sheep, and swine

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_DEVICE_NOT_FOUND (err u101))
(define-constant ERR_DEVICE_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_DATA (err u103))
(define-constant ERR_DEVICE_INACTIVE (err u104))
(define-constant ERR_INVALID_TIMESTAMP (err u105))
(define-constant ERR_DATA_TOO_OLD (err u106))

;; Device types
(define-constant DEVICE_TYPE_CATTLE u1)
(define-constant DEVICE_TYPE_SHEEP u2)
(define-constant DEVICE_TYPE_SWINE u3)

;; Health status constants
(define-constant STATUS_HEALTHY u1)
(define-constant STATUS_SICK u2)
(define-constant STATUS_CRITICAL u3)
(define-constant STATUS_DECEASED u4)

;; data vars
(define-data-var device-counter uint u0)
(define-data-var total-data-points uint u0)
(define-data-var oracle-active bool true)

;; Device registration data
(define-map devices
    { device-id: (string-ascii 64) }
    {
        owner: principal,
        device-type: uint,
        livestock-id: (string-ascii 32),
        location: (string-ascii 128),
        is-active: bool,
        registered-at: uint,
        last-update: uint
    }
)

;; Health data storage
(define-map health-data
    { device-id: (string-ascii 64), timestamp: uint }
    {
        heart-rate: uint,
        body-temperature: uint, ;; in celsius * 100 (e.g., 3865 = 38.65 degrees)
        activity-level: uint,   ;; 0-100 scale
        rumination-time: uint,  ;; minutes per hour
        location-x: uint,       ;; GPS coordinates * 10000
        location-y: uint,       ;; GPS coordinates * 10000
        health-status: uint,    ;; 1=healthy, 2=sick, 3=critical, 4=deceased
        environmental-temp: uint, ;; ambient temperature * 100
        humidity: uint,         ;; 0-100 percentage
        air-quality: uint       ;; 0-500 AQI scale
    }
)

;; Device authorization for automated systems
(define-map authorized-devices
    { device-id: (string-ascii 64) }
    { authorized: bool }
)

;; Emergency alerts
(define-map emergency-alerts
    { alert-id: uint }
    {
        device-id: (string-ascii 64),
        alert-type: uint, ;; 1=health critical, 2=deceased, 3=device malfunction
        timestamp: uint,
        resolved: bool,
        resolved-by: (optional principal)
    }
)

(define-data-var alert-counter uint u0)

;; public functions

;; Register a new IoT device
(define-public (register-device (device-id (string-ascii 64)) 
                                (device-type uint)
                                (livestock-id (string-ascii 32))
                                (location (string-ascii 128)))
    (let ((device-exists (is-some (map-get? devices { device-id: device-id }))))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (not device-exists) ERR_DEVICE_ALREADY_EXISTS)
        (asserts! (and (>= device-type u1) (<= device-type u3)) ERR_INVALID_DATA)
        
        (map-set devices 
            { device-id: device-id }
            {
                owner: tx-sender,
                device-type: device-type,
                livestock-id: livestock-id,
                location: location,
                is-active: true,
                registered-at: stacks-stacks-block-height,
                last-update: stacks-stacks-block-height
            }
        )
        
        (map-set authorized-devices
            { device-id: device-id }
            { authorized: true }
        )
        
        (var-set device-counter (+ (var-get device-counter) u1))
        (ok device-id)
    )
)

;; Submit health data from IoT device
(define-public (submit-health-data (device-id (string-ascii 64))
                                  (heart-rate uint)
                                  (body-temperature uint)
                                  (activity-level uint)
                                  (rumination-time uint)
                                  (location-x uint)
                                  (location-y uint)
                                  (health-status uint)
                                  (environmental-temp uint)
                                  (humidity uint)
                                  (air-quality uint))
    (let ((device-info (unwrap! (map-get? devices { device-id: device-id }) ERR_DEVICE_NOT_FOUND))
          (is-authorized (default-to false (get authorized (map-get? authorized-devices { device-id: device-id }))))
          (timestamp stacks-stacks-block-height))
        
        (asserts! (var-get oracle-active) ERR_UNAUTHORIZED)
        (asserts! (get is-active device-info) ERR_DEVICE_INACTIVE)
        (asserts! is-authorized ERR_UNAUTHORIZED)
        (asserts! (and (>= health-status u1) (<= health-status u4)) ERR_INVALID_DATA)
        (asserts! (<= activity-level u100) ERR_INVALID_DATA)
        (asserts! (<= humidity u100) ERR_INVALID_DATA)
        (asserts! (<= rumination-time u60) ERR_INVALID_DATA)
        
        ;; Store health data
        (map-set health-data
            { device-id: device-id, timestamp: timestamp }
            {
                heart-rate: heart-rate,
                body-temperature: body-temperature,
                activity-level: activity-level,
                rumination-time: rumination-time,
                location-x: location-x,
                location-y: location-y,
                health-status: health-status,
                environmental-temp: environmental-temp,
                humidity: humidity,
                air-quality: air-quality
            }
        )
        
        ;; Update device last-update timestamp
        (map-set devices
            { device-id: device-id }
            (merge device-info { last-update: timestamp })
        )
        
        ;; Generate emergency alert if critical or deceased
        (if (or (is-eq health-status STATUS_CRITICAL) (is-eq health-status STATUS_DECEASED))
            (let ((alert-id (+ (var-get alert-counter) u1)))
                (map-set emergency-alerts
                    { alert-id: alert-id }
                    {
                        device-id: device-id,
                        alert-type: (if (is-eq health-status STATUS_DECEASED) u2 u1),
                        timestamp: timestamp,
                        resolved: false,
                        resolved-by: none
                    }
                )
                (var-set alert-counter alert-id)
                (var-set total-data-points (+ (var-get total-data-points) u1))
                (ok alert-id)
            )
            (begin
                (var-set total-data-points (+ (var-get total-data-points) u1))
                (ok u0)
            )
        )
    )
)

;; Deactivate a device
(define-public (deactivate-device (device-id (string-ascii 64)))
    (let ((device-info (unwrap! (map-get? devices { device-id: device-id }) ERR_DEVICE_NOT_FOUND)))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (get is-active device-info) ERR_DEVICE_INACTIVE)
        
        (map-set devices
            { device-id: device-id }
            (merge device-info { is-active: false })
        )
        
        (map-set authorized-devices
            { device-id: device-id }
            { authorized: false }
        )
        
        (ok true)
    )
)

;; Resolve emergency alert
(define-public (resolve-alert (alert-id uint))
    (let ((alert-info (unwrap! (map-get? emergency-alerts { alert-id: alert-id }) ERR_DEVICE_NOT_FOUND)))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (not (get resolved alert-info)) ERR_INVALID_DATA)
        
        (map-set emergency-alerts
            { alert-id: alert-id }
            (merge alert-info { resolved: true, resolved-by: (some tx-sender) })
        )
        
        (ok true)
    )
)

;; Toggle oracle active status
(define-public (toggle-oracle-status)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set oracle-active (not (var-get oracle-active)))
        (ok (var-get oracle-active))
    )
)

;; read only functions

;; Get device information
(define-read-only (get-device-info (device-id (string-ascii 64)))
    (map-get? devices { device-id: device-id })
)

;; Get latest health data
(define-read-only (get-health-data (device-id (string-ascii 64)) (timestamp uint))
    (map-get? health-data { device-id: device-id, timestamp: timestamp })
)

;; Check if device is authorized
(define-read-only (is-device-authorized (device-id (string-ascii 64)))
    (default-to false (get authorized (map-get? authorized-devices { device-id: device-id })))
)

;; Get emergency alert
(define-read-only (get-emergency-alert (alert-id uint))
    (map-get? emergency-alerts { alert-id: alert-id })
)

;; Get oracle statistics
(define-read-only (get-oracle-stats)
    {
        total-devices: (var-get device-counter),
        total-data-points: (var-get total-data-points),
        total-alerts: (var-get alert-counter),
        oracle-active: (var-get oracle-active)
    }
)

;; Check device status by type
(define-read-only (get-device-status (device-id (string-ascii 64)))
    (match (map-get? devices { device-id: device-id })
        device-info {
            device-type: (get device-type device-info),
            is-active: (get is-active device-info),
            last-update: (get last-update device-info),
            livestock-id: (get livestock-id device-info)
        }
        none
    )
)

;; Get contract owner
(define-read-only (get-contract-owner)
    CONTRACT_OWNER
)

;; Check if caller is owner
(define-read-only (is-contract-owner (caller principal))
    (is-eq caller CONTRACT_OWNER)
)

;; Get device count
(define-read-only (get-device-count)
    (var-get device-counter)
)

;; private functions

;; Validate health data parameters
(define-private (validate-health-data (heart-rate uint) (body-temperature uint))
    (and
        (and (>= heart-rate u30) (<= heart-rate u200))  ;; Reasonable heart rate range
        (and (>= body-temperature u3500) (<= body-temperature u4200)) ;; 35-42 degrees celsius
    )
)

;; Calculate health score based on multiple parameters
(define-private (calculate-health-score (heart-rate uint) 
                                       (body-temperature uint) 
                                       (activity-level uint)
                                       (rumination-time uint))
    (let ((hr-score (if (and (>= heart-rate u60) (<= heart-rate u100)) u25 u0))
          (temp-score (if (and (>= body-temperature u3800) (<= body-temperature u3950)) u25 u0))
          (activity-score (if (>= activity-level u20) u25 u0))
          (rumination-score (if (>= rumination-time u30) u25 u0)))
        (+ hr-score temp-score activity-score rumination-score)
    )
)
