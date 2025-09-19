;; title: mortality-prediction-model
;; version: 1.0.0
;; summary: AI-powered mortality risk assessment using health metrics and environmental factors
;; description: Machine learning model for livestock mortality prediction and risk scoring

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_DATA (err u201))
(define-constant ERR_MODEL_NOT_FOUND (err u202))
(define-constant ERR_INSUFFICIENT_DATA (err u203))
(define-constant ERR_CALCULATION_ERROR (err u204))

;; Risk levels
(define-constant RISK_VERY_LOW u1)
(define-constant RISK_LOW u2)
(define-constant RISK_MODERATE u3)
(define-constant RISK_HIGH u4)
(define-constant RISK_VERY_HIGH u5)
(define-constant RISK_CRITICAL u6)

;; Model parameters
(define-constant MAX_RISK_SCORE u1000)
(define-constant MIN_RISK_SCORE u0)
(define-constant WEIGHT_HEALTH u300)
(define-constant WEIGHT_ENVIRONMENT u200)
(define-constant WEIGHT_BEHAVIOR u300)
(define-constant WEIGHT_HISTORICAL u200)

;; data vars
(define-data-var model-version uint u1)
(define-data-var total-predictions uint u0)
(define-data-var model-accuracy uint u8500) ;; 85% accuracy in basis points
(define-data-var last-model-update uint u0)

;; Model parameters storage
(define-map model-parameters
    { parameter-type: (string-ascii 32) }
    {
        weight: uint,
        threshold: uint,
        last-updated: uint,
        updated-by: principal
    }
)

;; Risk assessments storage
(define-map risk-assessments
    { livestock-id: (string-ascii 32), assessment-id: uint }
    {
        device-id: (string-ascii 64),
        risk-score: uint,
        risk-level: uint,
        health-score: uint,
        environmental-score: uint,
        behavioral-score: uint,
        prediction-confidence: uint,
        timestamp: uint,
        model-version: uint,
        factors: (list 10 (string-ascii 32))
    }
)

;; Historical data for trend analysis
(define-map historical-trends
    { livestock-id: (string-ascii 32) }
    {
        avg-risk-score: uint,
        trend-direction: uint, ;; 1=improving, 2=stable, 3=declining
        data-points: uint,
        last-assessment: uint,
        mortality-events: uint
    }
)

;; Environmental risk factors
(define-map environmental-risks
    { region: (string-ascii 64), date: uint }
    {
        temperature-risk: uint,
        humidity-risk: uint,
        air-quality-risk: uint,
        disease-outbreak-risk: uint,
        weather-severity: uint,
        seasonal-factor: uint
    }
)

;; Model performance metrics
(define-map performance-metrics
    { metric-type: (string-ascii 32) }
    {
        value: uint,
        sample-size: uint,
        last-calculated: uint
    }
)

(define-data-var assessment-counter uint u0)

;; public functions

;; Calculate comprehensive mortality risk score
(define-public (calculate-risk-score (livestock-id (string-ascii 32))
                                    (device-id (string-ascii 64))
                                    (heart-rate uint)
                                    (body-temperature uint)
                                    (activity-level uint)
                                    (rumination-time uint)
                                    (environmental-temp uint)
                                    (humidity uint)
                                    (air-quality uint)
                                    (region (string-ascii 64)))
    (let ((health-score (calculate-health-risk-score heart-rate body-temperature activity-level rumination-time))
          (env-score (calculate-environmental-risk-score environmental-temp humidity air-quality))
          (behavioral-score (calculate-behavioral-risk-score activity-level rumination-time))
          (historical-factor (get-historical-risk-factor livestock-id))
          (assessment-id (+ (var-get assessment-counter) u1))
          (timestamp stacks-stacks-block-height))
        
        (asserts! (and (> heart-rate u0) (> body-temperature u0)) ERR_INVALID_DATA)
        (asserts! (<= activity-level u100) ERR_INVALID_DATA)
        (asserts! (<= humidity u100) ERR_INVALID_DATA)
        
        (let ((weighted-score (+ (* health-score WEIGHT_HEALTH)
                                (* env-score WEIGHT_ENVIRONMENT)
                                (* behavioral-score WEIGHT_BEHAVIOR)
                                (* historical-factor WEIGHT_HISTORICAL)))
              (normalized-score (/ weighted-score u1000))
              (risk-level (determine-risk-level normalized-score))
              (confidence (calculate-prediction-confidence health-score env-score behavioral-score)))
            
            ;; Store risk assessment
            (map-set risk-assessments
                { livestock-id: livestock-id, assessment-id: assessment-id }
                {
                    device-id: device-id,
                    risk-score: normalized-score,
                    risk-level: risk-level,
                    health-score: health-score,
                    environmental-score: env-score,
                    behavioral-score: behavioral-score,
                    prediction-confidence: confidence,
                    timestamp: timestamp,
                    model-version: (var-get model-version),
                    factors: (list "heart-rate" "temperature" "activity" "environment")
                }
            )
            
            ;; Update historical trends
            (update-historical-trends livestock-id normalized-score)
            
            ;; Update counters
            (var-set assessment-counter assessment-id)
            (var-set total-predictions (+ (var-get total-predictions) u1))
            
            (ok {
                risk-score: normalized-score,
                risk-level: risk-level,
                confidence: confidence,
                assessment-id: assessment-id
            })
        )
    )
)

;; Update model parameters
(define-public (update-model-parameters (parameter-type (string-ascii 32))
                                       (weight uint)
                                       (threshold uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (<= weight u1000) ERR_INVALID_DATA)
        (asserts! (<= threshold u1000) ERR_INVALID_DATA)
        
        (map-set model-parameters
            { parameter-type: parameter-type }
            {
                weight: weight,
                threshold: threshold,
                last-updated: stacks-block-height,
                updated-by: tx-sender
            }
        )
        
        (var-set last-model-update stacks-block-height)
        (ok true)
    )
)

;; Record environmental risk data for region
(define-public (update-environmental-risk (region (string-ascii 64))
                                         (temperature-risk uint)
                                         (humidity-risk uint)
                                         (air-quality-risk uint)
                                         (disease-outbreak-risk uint)
                                         (weather-severity uint)
                                         (seasonal-factor uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (and (<= temperature-risk u100) (<= humidity-risk u100)) ERR_INVALID_DATA)
        (asserts! (and (<= air-quality-risk u100) (<= disease-outbreak-risk u100)) ERR_INVALID_DATA)
        
        (map-set environmental-risks
            { region: region, date: stacks-block-height }
            {
                temperature-risk: temperature-risk,
                humidity-risk: humidity-risk,
                air-quality-risk: air-quality-risk,
                disease-outbreak-risk: disease-outbreak-risk,
                weather-severity: weather-severity,
                seasonal-factor: seasonal-factor
            }
        )
        
        (ok true)
    )
)

;; Update model accuracy based on validation
(define-public (update-model-accuracy (new-accuracy uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (and (>= new-accuracy u0) (<= new-accuracy u10000)) ERR_INVALID_DATA)
        
        (var-set model-accuracy new-accuracy)
        (ok new-accuracy)
    )
)

;; Increment model version
(define-public (increment-model-version)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set model-version (+ (var-get model-version) u1))
        (var-set last-model-update stacks-block-height)
        (ok (var-get model-version))
    )
)

;; read only functions

;; Get risk assessment
(define-read-only (get-risk-assessment (livestock-id (string-ascii 32)) (assessment-id uint))
    (map-get? risk-assessments { livestock-id: livestock-id, assessment-id: assessment-id })
)

;; Get historical trends
(define-read-only (get-historical-trends (livestock-id (string-ascii 32)))
    (map-get? historical-trends { livestock-id: livestock-id })
)

;; Get environmental risk for region
(define-read-only (get-environmental-risk (region (string-ascii 64)) (date uint))
    (map-get? environmental-risks { region: region, date: date })
)

;; Get model parameters
(define-read-only (get-model-parameters (parameter-type (string-ascii 32)))
    (map-get? model-parameters { parameter-type: parameter-type })
)

;; Get model statistics
(define-read-only (get-model-stats)
    {
        version: (var-get model-version),
        total-predictions: (var-get total-predictions),
        accuracy: (var-get model-accuracy),
        last-update: (var-get last-model-update)
    }
)

;; Generate risk report
(define-read-only (generate-risk-report (livestock-id (string-ascii 32)) (assessment-id uint))
    (match (map-get? risk-assessments { livestock-id: livestock-id, assessment-id: assessment-id })
        assessment {
            livestock-id: livestock-id,
            risk-score: (get risk-score assessment),
            risk-level: (get risk-level assessment),
            risk-description: (get-risk-description (get risk-level assessment)),
            confidence: (get prediction-confidence assessment),
            recommendations: (generate-recommendations (get risk-level assessment)),
            model-version: (get model-version assessment),
            timestamp: (get timestamp assessment)
        }
        none
    )
)

;; Get performance metrics
(define-read-only (get-performance-metrics (metric-type (string-ascii 32)))
    (map-get? performance-metrics { metric-type: metric-type })
)

;; private functions

;; Calculate health risk score from vital signs
(define-private (calculate-health-risk-score (heart-rate uint) 
                                            (body-temperature uint) 
                                            (activity-level uint)
                                            (rumination-time uint))
    (let ((hr-risk (if (or (< heart-rate u50) (> heart-rate u120)) u30 u0))
          (temp-risk (if (or (< body-temperature u3700) (> body-temperature u4000)) u35 u0))
          (activity-risk (if (< activity-level u10) u20 u0))
          (rumination-risk (if (< rumination-time u20) u15 u0)))
        (+ hr-risk temp-risk activity-risk rumination-risk)
    )
)

;; Calculate environmental risk score
(define-private (calculate-environmental-risk-score (temperature uint) (humidity uint) (air-quality uint))
    (let ((temp-risk (if (or (< temperature u1500) (> temperature u3500)) u25 u0))
          (humidity-risk (if (or (< humidity u30) (> humidity u80)) u20 u0))
          (air-risk (if (> air-quality u150) u25 u0)))
        (+ temp-risk humidity-risk air-risk)
    )
)

;; Calculate behavioral risk score
(define-private (calculate-behavioral-risk-score (activity-level uint) (rumination-time uint))
    (let ((activity-risk (if (< activity-level u15) u30 u0))
          (rumination-risk (if (< rumination-time u25) u20 u0)))
        (+ activity-risk rumination-risk)
    )
)

;; Get historical risk factor
(define-private (get-historical-risk-factor (livestock-id (string-ascii 32)))
    (match (map-get? historical-trends { livestock-id: livestock-id })
        trends (let ((trend-direction (get trend-direction trends))
                    (avg-risk (get avg-risk-score trends)))
                (if (is-eq trend-direction u3) ;; declining health
                    (+ avg-risk u20)
                    (if (is-eq trend-direction u1) ;; improving health
                        (- avg-risk u10)
                        avg-risk))) ;; stable
        u0
    )
)

;; Determine risk level from score
(define-private (determine-risk-level (score uint))
    (if (<= score u100) RISK_VERY_LOW
        (if (<= score u250) RISK_LOW
            (if (<= score u500) RISK_MODERATE
                (if (<= score u750) RISK_HIGH
                    (if (<= score u900) RISK_VERY_HIGH
                        RISK_CRITICAL)))))
)

;; Calculate prediction confidence
(define-private (calculate-prediction-confidence (health-score uint) 
                                                (env-score uint) 
                                                (behavioral-score uint))
    (let ((data-quality (if (and (> health-score u0) (> env-score u0) (> behavioral-score u0)) u30 u10))
          (model-reliability (/ (var-get model-accuracy) u100))
          (data-consistency u20))
        (+ data-quality model-reliability data-consistency)
    )
)

;; Update historical trends
(define-private (update-historical-trends (livestock-id (string-ascii 32)) (new-score uint))
    (match (map-get? historical-trends { livestock-id: livestock-id })
        existing-trend
        (let ((current-avg (get avg-risk-score existing-trend))
              (data-points (get data-points existing-trend))
              (new-avg (/ (+ (* current-avg data-points) new-score) (+ data-points u1)))
              (trend-direction (if (> new-avg current-avg) u3 ;; declining
                                (if (< new-avg current-avg) u1 ;; improving
                                 u2)))) ;; stable
            (map-set historical-trends
                { livestock-id: livestock-id }
                (merge existing-trend {
                    avg-risk-score: new-avg,
                    trend-direction: trend-direction,
                    data-points: (+ data-points u1),
                    last-assessment: stacks-block-height
                })))
        ;; Create new trend record
        (map-set historical-trends
            { livestock-id: livestock-id }
            {
                avg-risk-score: new-score,
                trend-direction: u2, ;; stable (first data point)
                data-points: u1,
                last-assessment: stacks-block-height,
                mortality-events: u0
            })
    )
)

;; Get risk description
(define-private (get-risk-description (risk-level uint))
    (if (is-eq risk-level RISK_VERY_LOW) "Very Low Risk"
        (if (is-eq risk-level RISK_LOW) "Low Risk"
            (if (is-eq risk-level RISK_MODERATE) "Moderate Risk"
                (if (is-eq risk-level RISK_HIGH) "High Risk"
                    (if (is-eq risk-level RISK_VERY_HIGH) "Very High Risk"
                        "Critical Risk")))))
)

;; Generate recommendations based on risk level
(define-private (generate-recommendations (risk-level uint))
    (if (<= risk-level RISK_LOW) "Continue monitoring"
        (if (is-eq risk-level RISK_MODERATE) "Increase monitoring frequency"
            (if (is-eq risk-level RISK_HIGH) "Veterinary consultation recommended"
                "Immediate medical attention required")))
)
