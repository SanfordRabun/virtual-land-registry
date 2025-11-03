;; title: land-registry
;; version: 1.0.0
;; summary: Virtual land ownership and development platform
;; description: Manages metaverse land parcels with coordinates, ownership, building permissions, and metadata

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-parcel-exists (err u101))
(define-constant err-parcel-not-found (err u102))
(define-constant err-not-parcel-owner (err u103))
(define-constant err-invalid-coordinates (err u104))
(define-constant err-transfer-failed (err u105))
(define-constant err-permission-denied (err u106))
(define-constant err-invalid-size (err u107))
(define-constant err-parcel-locked (err u108))

(define-constant parcel-registration-fee u5000000) ;; 5 STX
(define-constant min-parcel-size u1)
(define-constant max-parcel-size u1000)
(define-constant max-coordinate u1000000)

;; Zoning types
(define-constant zone-residential u1)
(define-constant zone-commercial u2)
(define-constant zone-industrial u3)
(define-constant zone-recreational u4)
(define-constant zone-mixed u5)

;; data vars
(define-data-var total-parcels-registered uint u0)
(define-data-var total-transfers uint u0)
(define-data-var platform-revenue uint u0)
(define-data-var registry-paused bool false)

;; data maps
;; Main land parcel registry
(define-map land-parcels
  { x: uint, y: uint, z: uint }
  {
    owner: principal,
    parcel-id: uint,
    size: uint,
    registered-at: uint,
    zoning: uint,
    building-permitted: bool,
    developed: bool,
    locked: bool
  }
)

;; Parcel metadata
(define-map parcel-metadata
  { parcel-id: uint }
  {
    name: (string-ascii 64),
    description: (string-ascii 256),
    metadata-uri: (string-ascii 256),
    last-updated: uint
  }
)

;; Building permissions by parcel ID
(define-map building-permissions
  { parcel-id: uint }
  {
    max-height: uint,
    max-structures: uint,
    permitted-uses: (list 10 uint),
    restrictions: (string-ascii 256)
  }
)

;; Ownership history for transparency
(define-map ownership-history
  { parcel-id: uint, version: uint }
  {
    previous-owner: principal,
    new-owner: principal,
    transferred-at: uint,
    transfer-price: uint
  }
)

;; Parcel listings for sale
(define-map parcel-listings
  { parcel-id: uint }
  {
    seller: principal,
    price: uint,
    listed-at: uint,
    active: bool
  }
)

;; Adjacent parcels tracking
(define-map adjacent-parcels
  { parcel-id: uint }
  {
    north: (optional uint),
    south: (optional uint),
    east: (optional uint),
    west: (optional uint)
  }
)

;; Parcel ID counter
(define-data-var next-parcel-id uint u1)

;; public functions

;; Register a new land parcel
(define-public (register-parcel 
  (x uint) 
  (y uint) 
  (z uint) 
  (size uint)
  (zoning uint)
)
  (let
    (
      (caller tx-sender)
      (parcel-id (var-get next-parcel-id))
    )
    (asserts! (not (var-get registry-paused)) err-permission-denied)
    (asserts! (<= x max-coordinate) err-invalid-coordinates)
    (asserts! (<= y max-coordinate) err-invalid-coordinates)
    (asserts! (<= z max-coordinate) err-invalid-coordinates)
    (asserts! (>= size min-parcel-size) err-invalid-size)
    (asserts! (<= size max-parcel-size) err-invalid-size)
    (asserts! (is-none (map-get? land-parcels { x: x, y: y, z: z })) err-parcel-exists)
    
    ;; Transfer registration fee
    (try! (stx-transfer? parcel-registration-fee caller contract-owner))
    
    ;; Register parcel
    (map-set land-parcels
      { x: x, y: y, z: z }
      {
        owner: caller,
        parcel-id: parcel-id,
        size: size,
        registered-at: stacks-block-height,
        zoning: zoning,
        building-permitted: true,
        developed: false,
        locked: false
      }
    )
    
    ;; Initialize metadata
    (map-set parcel-metadata
      { parcel-id: parcel-id }
      {
        name: "",
        description: "",
        metadata-uri: "",
        last-updated: stacks-block-height
      }
    )
    
    ;; Update stats
    (var-set next-parcel-id (+ parcel-id u1))
    (var-set total-parcels-registered (+ (var-get total-parcels-registered) u1))
    (var-set platform-revenue (+ (var-get platform-revenue) parcel-registration-fee))
    
    (ok parcel-id)
  )
)

;; Transfer land parcel ownership
(define-public (transfer-land (x uint) (y uint) (z uint) (new-owner principal))
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
      (parcel-id (get parcel-id parcel))
      (transfer-version (+ (get-transfer-count parcel-id) u1))
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    (asserts! (not (get locked parcel)) err-parcel-locked)
    
    ;; Update ownership
    (map-set land-parcels
      { x: x, y: y, z: z }
      (merge parcel { owner: new-owner })
    )
    
    ;; Record transfer history
    (map-set ownership-history
      { parcel-id: parcel-id, version: transfer-version }
      {
        previous-owner: caller,
        new-owner: new-owner,
        transferred-at: stacks-block-height,
        transfer-price: u0
      }
    )
    
    ;; Update stats
    (var-set total-transfers (+ (var-get total-transfers) u1))
    
    (ok true)
  )
)

;; Set building permission status
(define-public (set-building-permission (x uint) (y uint) (z uint) (permitted bool))
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    
    (map-set land-parcels
      { x: x, y: y, z: z }
      (merge parcel { building-permitted: permitted })
    )
    
    (ok true)
  )
)

;; Update parcel metadata
(define-public (update-metadata
  (x uint)
  (y uint)
  (z uint)
  (name (string-ascii 64))
  (description (string-ascii 256))
  (metadata-uri (string-ascii 256))
)
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
      (parcel-id (get parcel-id parcel))
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    
    (map-set parcel-metadata
      { parcel-id: parcel-id }
      {
        name: name,
        description: description,
        metadata-uri: metadata-uri,
        last-updated: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Set building permissions details
(define-public (set-building-details
  (x uint)
  (y uint)
  (z uint)
  (max-height uint)
  (max-structures uint)
  (restrictions (string-ascii 256))
)
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
      (parcel-id (get parcel-id parcel))
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    
    (map-set building-permissions
      { parcel-id: parcel-id }
      {
        max-height: max-height,
        max-structures: max-structures,
        permitted-uses: (list),
        restrictions: restrictions
      }
    )
    
    (ok true)
  )
)

;; Mark parcel as developed
(define-public (mark-developed (x uint) (y uint) (z uint))
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    (asserts! (get building-permitted parcel) err-permission-denied)
    
    (map-set land-parcels
      { x: x, y: y, z: z }
      (merge parcel { developed: true })
    )
    
    (ok true)
  )
)

;; List parcel for sale
(define-public (list-parcel-for-sale (x uint) (y uint) (z uint) (price uint))
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
      (parcel-id (get parcel-id parcel))
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    (asserts! (not (get locked parcel)) err-parcel-locked)
    
    (map-set parcel-listings
      { parcel-id: parcel-id }
      {
        seller: caller,
        price: price,
        listed-at: stacks-block-height,
        active: true
      }
    )
    
    (ok true)
  )
)

;; Buy listed parcel
(define-public (buy-parcel (x uint) (y uint) (z uint))
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (parcel-id (get parcel-id parcel))
      (listing (unwrap! (map-get? parcel-listings { parcel-id: parcel-id }) err-parcel-not-found))
      (caller tx-sender)
      (seller (get seller listing))
      (price (get price listing))
      (transfer-version (+ (get-transfer-count parcel-id) u1))
    )
    (asserts! (get active listing) err-permission-denied)
    (asserts! (not (is-eq caller seller)) err-permission-denied)
    
    ;; Transfer payment to seller
    (try! (stx-transfer? price caller seller))
    
    ;; Transfer ownership
    (map-set land-parcels
      { x: x, y: y, z: z }
      (merge parcel { owner: caller })
    )
    
    ;; Deactivate listing
    (map-set parcel-listings
      { parcel-id: parcel-id }
      (merge listing { active: false })
    )
    
    ;; Record transfer
    (map-set ownership-history
      { parcel-id: parcel-id, version: transfer-version }
      {
        previous-owner: seller,
        new-owner: caller,
        transferred-at: stacks-block-height,
        transfer-price: price
      }
    )
    
    (var-set total-transfers (+ (var-get total-transfers) u1))
    
    (ok true)
  )
)

;; Lock parcel from transfers
(define-public (lock-parcel (x uint) (y uint) (z uint))
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    
    (map-set land-parcels
      { x: x, y: y, z: z }
      (merge parcel { locked: true })
    )
    
    (ok true)
  )
)

;; Unlock parcel
(define-public (unlock-parcel (x uint) (y uint) (z uint))
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    
    (map-set land-parcels
      { x: x, y: y, z: z }
      (merge parcel { locked: false })
    )
    
    (ok true)
  )
)

;; Change parcel zoning (owner only for now)
(define-public (change-zoning (x uint) (y uint) (z uint) (new-zoning uint))
  (let
    (
      (parcel (unwrap! (map-get? land-parcels { x: x, y: y, z: z }) err-parcel-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq (get owner parcel) caller) err-not-parcel-owner)
    
    (map-set land-parcels
      { x: x, y: y, z: z }
      (merge parcel { zoning: new-zoning })
    )
    
    (ok true)
  )
)

;; read only functions

;; Get parcel information by coordinates
(define-read-only (get-parcel-info (x uint) (y uint) (z uint))
  (ok (map-get? land-parcels { x: x, y: y, z: z }))
)

;; Get parcel metadata
(define-read-only (get-parcel-metadata (parcel-id uint))
  (ok (map-get? parcel-metadata { parcel-id: parcel-id }))
)

;; Get building permissions
(define-read-only (get-building-permissions (parcel-id uint))
  (ok (map-get? building-permissions { parcel-id: parcel-id }))
)

;; Check if coordinates are available
(define-read-only (is-parcel-available (x uint) (y uint) (z uint))
  (ok (is-none (map-get? land-parcels { x: x, y: y, z: z })))
)

;; Check ownership
(define-read-only (check-ownership (x uint) (y uint) (z uint) (address principal))
  (match (map-get? land-parcels { x: x, y: y, z: z })
    parcel (ok (is-eq (get owner parcel) address))
    (ok false)
  )
)

;; Get ownership history
(define-read-only (get-ownership-history (parcel-id uint) (version uint))
  (ok (map-get? ownership-history { parcel-id: parcel-id, version: version }))
)

;; Get listing info
(define-read-only (get-listing-info (parcel-id uint))
  (ok (map-get? parcel-listings { parcel-id: parcel-id }))
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  (ok {
    total-parcels: (var-get total-parcels-registered),
    total-transfers: (var-get total-transfers),
    platform-revenue: (var-get platform-revenue),
    paused: (var-get registry-paused)
  })
)

;; Get adjacent parcels
(define-read-only (get-adjacent-parcels (parcel-id uint))
  (ok (map-get? adjacent-parcels { parcel-id: parcel-id }))
)

;; private functions

;; Get transfer count for a parcel
(define-private (get-transfer-count (parcel-id uint))
  u1
)
