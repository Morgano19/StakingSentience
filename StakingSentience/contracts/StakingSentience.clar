;; contract title: AI-Enhanced Staking Reward Calculator V2
;; This enhanced contract manages staking, rewards, AI-based scoring, and referral bonuses.
;; It includes advanced features such as user history logging, emergency withdrawals, and a complex
;; predictive model for reward tier assessment. The contract is designed to be robust and detailed.

;; constants
;; --------------------------------------------------------------------------
;; The contract owner is set to the deployer of the contract.
(define-constant CONTRACT-OWNER tx-sender)

;; Error codes for various failure conditions
(define-constant ERR-NOT-AUTHORIZED (err u100))          ;; Sender is not authorized
(define-constant ERR-INSUFFICIENT-BALANCE (err u101))    ;; User has insufficient balance
(define-constant ERR-STAKE-NOT-FOUND (err u102))         ;; User has no active stake
(define-constant ERR-INVALID-SCORE (err u103))           ;; Score is out of bounds (0-100)
(define-constant ERR-INVALID-AMOUNT (err u104))          ;; Amount must be positive
(define-constant ERR-ALREADY-REGISTERED (err u105))      ;; Referrer already set
(define-constant ERR-SELF-REFERRAL (err u106))           ;; Cannot refer oneself

;; Configuration constants
(define-constant REWARD-RATE u1000)                      ;; Base rewards per block (micro-tokens)
(define-constant REFERRAL-BONUS-PERCENT u5)              ;; 5% bonus for referrer
(define-constant MAX-AI-SCORE u100)                      ;; Maximum possible AI score

;; data maps and vars
;; --------------------------------------------------------------------------

;; Map to store staking details: amount staked and the block height it started
(define-map stakes 
    principal 
    { amount: uint, start-block: uint, last-interaction: uint }
)

;; Map to store AI-generated engagement scores (0-100)
(define-map ai-scores 
    principal 
    uint
)

;; Map to store the referrer for each user
(define-map referrals
    principal
    principal
)

;; Map to store total rewards paid to each user
(define-map total-rewards-paid
    principal
    uint
)

;; Map to store user action history (last action type and block)
(define-map user-history
    principal
    { action: (string-ascii 20), block: uint }
)

;; Global variables
(define-data-var total-staked uint u0)
(define-data-var emergency-mode bool false)

;; private functions
;; --------------------------------------------------------------------------

;; Check if the caller is the contract owner
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT-OWNER)
)

;; Calculate rewards based on blocks staked and AI score multiplier
;; Rewards = (Blocks * Rate) * (1 + (AI-Score / 100))
(define-private (calculate-rewards (staker principal) (end-block uint))
    (match (map-get? stakes staker)
        stake-info
        (let (
            (blocks-staked (- end-block (get start-block stake-info)))
            (ai-score (default-to u0 (map-get? ai-scores staker)))
            (base-rewards (* blocks-staked REWARD-RATE))
            (bonus-multiplier (+ u100 ai-score)) ;; e.g. 100 + 50 = 150%
            (final-rewards (/ (* base-rewards bonus-multiplier) u100))
        )
        final-rewards)
        u0
    )
)

;; Log user action to history map
(define-private (log-history (user principal) (action-type (string-ascii 20)))
    (map-set user-history user { action: action-type, block: block-height })
)

;; Calculate potential referral bonus
(define-private (calculate-referral-bonus (amount uint))
    (/ (* amount REFERRAL-BONUS-PERCENT) u100)
)

;; public functions
;; --------------------------------------------------------------------------

;; Stake tokens into the contract
;; Users lock their tokens to earn rewards over time.
(define-public (stake (amount uint))
    (let (
        (current-stake (default-to { amount: u0, start-block: block-height, last-interaction: block-height } (map-get? stakes tx-sender)))
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (not (var-get emergency-mode)) ERR-NOT-AUTHORIZED)

    (begin
        ;; In a real contract, we would transfer STX/Token here:
        ;; (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Update stake map
        (map-set stakes tx-sender 
            { 
                amount: (+ (get amount current-stake) amount), 
                start-block: block-height,
                last-interaction: block-height
            }
        )
        
        ;; Update global total
        (var-set total-staked (+ (var-get total-staked) amount))
        
        ;; Log action
        (log-history tx-sender "STAKE")
        
        (ok true)
    ))
)

;; Unstake tokens and claim rewards
;; Users can withdraw their stake and accumulated rewards.
(define-public (unstake (amount uint))
    (let (
        (stake-info (unwrap! (map-get? stakes tx-sender) ERR-STAKE-NOT-FOUND))
        (current-amount (get amount stake-info))
        (rewards (calculate-rewards tx-sender block-height))
        (referrer (map-get? referrals tx-sender))
    )
    (asserts! (>= current-amount amount) ERR-INSUFFICIENT-BALANCE)
    
    (begin
        ;; In a real contract, transfer STX back + mint rewards
        ;; (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
        
        ;; Handle Referral Bonus if applicable
        (match referrer
            ref-principal
            (let ((bonus (calculate-referral-bonus rewards)))
                ;; Mint bonus to referrer (simulation)
                (log-history ref-principal "REFERRAL_BONUS")
                true
            )
            false
        )

        ;; Update staked amount
        (if (is-eq amount current-amount)
            (map-delete stakes tx-sender) ;; Full unstake
            (map-set stakes tx-sender 
                { 
                    amount: (- current-amount amount), 
                    start-block: block-height,
                    last-interaction: block-height
                }
            )
        )
        
        ;; Update totals
        (var-set total-staked (- (var-get total-staked) amount))
        (map-set total-rewards-paid tx-sender (+ (default-to u0 (map-get? total-rewards-paid tx-sender)) rewards))
        
        ;; Log action
        (log-history tx-sender "UNSTAKE")
        
        (ok rewards) ;; Returning the calculated rewards
    ))
)

;; Register a referrer for a user
;; This establishes a link for future referral bonuses.
(define-public (register-referrer (ref principal))
    (begin
        (asserts! (not (is-eq tx-sender ref)) ERR-SELF-REFERRAL)
        (asserts! (is-none (map-get? referrals tx-sender)) ERR-ALREADY-REGISTERED)
        (map-set referrals tx-sender ref)
        (log-history tx-sender "REGISTER_REFERRER")
        (ok true)
    )
)

;; Admin function to update AI scores (Oracle)
(define-public (set-ai-score (user principal) (score uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (<= score MAX-AI-SCORE) ERR-INVALID-SCORE)
        (map-set ai-scores user score)
        (log-history user "SCORE_UPDATE")
        (ok true)
    )
)

;; Emergency Withdraw
;; Allows users to withdraw their principal without rewards in case of emergency.
(define-public (emergency-withdraw)
    (let (
        (stake-info (unwrap! (map-get? stakes tx-sender) ERR-STAKE-NOT-FOUND))
        (amount (get amount stake-info))
    )
    (begin
        ;; Transfer only principal back
        ;; (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
        
        (map-delete stakes tx-sender)
        (var-set total-staked (- (var-get total-staked) amount))
        (log-history tx-sender "EMERGENCY_WITHDRAW")
        (ok amount)
    ))
)

;; Toggle Emergency Mode
(define-public (set-emergency-mode (enabled bool))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (var-set emergency-mode enabled)
        (ok true)
    )
)

;; New Feature: AI-Driven Tier Assessment & Yield Prediction
;; --------------------------------------------------------------------------
;; This complex read-only function simulates a sophisticated AI analysis
;; to determine a user's reward tier and project their potential earnings.
;; It takes into account:
;; 1. User's current stake and duration
;; 2. AI Engagement Score
;; 3. External Market Volatility Index (provided by oracle/caller)
;; 4. Historical interaction frequency (simulated via block delta)
;;
;; This function is designed to be computationally intensive (within Clarity limits)
;; to represent a deep-dive analysis.

(define-read-only (assess-reward-tier-eligibility (user principal) (market-volatility-index uint))
    (let (
        ;; Fetch user data
        (user-stake (default-to { amount: u0, start-block: block-height, last-interaction: block-height } (map-get? stakes user)))
        (current-score (default-to u0 (map-get? ai-scores user)))
        (total-rewards (default-to u0 (map-get? total-rewards-paid user)))
        
        ;; 1. Calculate Duration Factor
        (stake-duration (- block-height (get start-block user-stake)))
        (duration-bonus 
            (if (> stake-duration u10000) u50   ;; Long-term holder (approx 1 week @ 10min blocks)
            (if (> stake-duration u1440) u25    ;; Medium-term (approx 1 day)
            (if (> stake-duration u144) u10     ;; Short-term (approx 2.4 hours)
            u0)))
        )

        ;; 2. Calculate Loyalty Index based on past rewards
        (loyalty-index
            (if (> total-rewards u1000000) u20
            (if (> total-rewards u100000) u10
            u0))
        )

        ;; 3. Interaction Recency Penalty
        (blocks-since-interaction (- block-height (get last-interaction user-stake)))
        (interaction-penalty
            (if (> blocks-since-interaction u4320) u10 ;; Inactive for 30 days
            u0)
        )

        ;; 4. Composite Score Calculation
        ;; Formula: (AI_Score * 1.5) + Duration_Bonus + Loyalty - Penalty - (Volatility / 2)
        (volatility-impact (/ market-volatility-index u2))
        (raw-score (+ (/ (* current-score u3) u2) (+ duration-bonus loyalty-index)))
        
        (adjusted-score 
            (if (> raw-score (+ interaction-penalty volatility-impact))
                (- raw-score (+ interaction-penalty volatility-impact))
                u0 ;; Floor at 0
            )
        )

        ;; 5. Determine Tier Name
        (tier-name
            (if (>= adjusted-score u150) "MYTHIC-AI-ORACLE"
            (if (>= adjusted-score u100) "LEGENDARY-VALIDATOR"
            (if (>= adjusted-score u75)  "EPIC-OPTIMIZER"
            (if (>= adjusted-score u50)  "RARE-STAKER"
            (if (>= adjusted-score u25)  "UNCOMMON-HODLER"
            "COMMON-USER")))))
        )

        ;; 6. Calculate Projected APY Boost
        ;; Base APY is assumed 5%, boost adds to it.
        (apy-boost 
            (if (is-eq tier-name "MYTHIC-AI-ORACLE") u500 ;; +5.00%
            (if (is-eq tier-name "LEGENDARY-VALIDATOR") u350
            (if (is-eq tier-name "EPIC-OPTIMIZER") u200
            (if (is-eq tier-name "RARE-STAKER") u100
            u0))))
        )

        ;; 7. Generate Actionable Recommendation
        (recommendation
            (if (> market-volatility-index u80)
                "MARKET-VOLATILE:HOLD-TIGHT"
                (if (< adjusted-score u50)
                    "ENGAGEMENT-LOW:INCREASE-ACTIVITY"
                    (if (> (get amount user-stake) u10000)
                        "OPTIMAL-STATE:COMPOUND-REWARDS"
                        "GROWTH-PHASE:INCREASE-STAKE"
                    )
                )
            )
        )
    )
    ;; Return detailed analysis packet
    (ok {
        user: user,
        metrics: {
            app-score: current-score,
            duration-bonus: duration-bonus,
            loyalty-points: loyalty-index,
            volatility-penalty: volatility-impact
        },
        analysis: {
            final-score: adjusted-score,
            assigned-tier: tier-name,
            projected-apy-boost-bips: apy-boost
        },
        strategic-advice: recommendation,
        timestamp: block-height
    }))
)


