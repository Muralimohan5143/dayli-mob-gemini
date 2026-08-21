# DAYLI MASTER CONTEXT

## 1. Project

Dayli is a multi-role local commerce and service platform.

Primary technology:

* Flutter mobile/web frontend
* Laravel REST API
* MySQL
* Redis queues
* Laravel Scheduler / Cron
* Firebase Cloud Messaging
* Android APK deployment
* Admin web application

Primary operating zone currently:

* Zone 1 — Kurnool Checkpost

---

## 2. Main User Roles

* Customer
* Vendor
* Workman
* Workman Delivery Boy
* Zone Manager
* Admin

A user may have multiple roles.

Example:

A milk delivery person can have:

* workman
* workman-delivery-boy
* customer

---

## 3. Main Flutter Navigation

### My Day

Personal assistant/dashboard including:

* Weather
* Panchang
* Gita
* Health
* Astrology
* Quotes
* Stories
* Movies
* Music
* News
* Cricket
* Gold
* Silver
* Petrol
* Recipes
* Fun facts
* Notes
* Todos
* Routines

### Shop

* Products
* Orders
* Subscriptions
* Invoices / Payments
* Home Food

### My Jobs

* My Supplies
* My Services

---

## 4. Backend Architecture

Flutter communicates with Laravel through REST APIs.

Laravel handles:

* Authentication
* Users and roles
* Zones
* Products
* Vendors
* Workmen
* Services
* Milk subscriptions
* Daily order generation
* Orders
* Delivery
* Vendor supplies
* Reconciliation
* Invoices
* Payments
* UPI verification
* Notifications
* Home Food
* Outbox processing

Redis is used for queued jobs/events.

Cron/Laravel Scheduler handles automated daily and monthly operations.

Firebase Cloud Messaging is used for mobile/web notifications.

---

## 5. Service Architecture

Main relationship:

```text
services
    ↓
service_variants
    ↓
vendor_zone_services
workman_zone_services
```

Example:

```text
Service:
Delivery Service

Service Variant:
Milk Delivery
```

Workmen/vendors must have the appropriate approved zone service before accessing relevant functionality.

---

## 6. Milk Subscription Architecture

Historical and current milk processing follows roughly:

```text
Customer
   ↓
Subscription / Change Requests
   ↓
Draft Orders
   ↓
GenerateDailyOrders
   ↓
Orders
   ↓
Order Items
   ↓
Delivery
   ↓
Reconciliation
   ↓
Monthly Invoice
   ↓
Payment / Allocation
```

Historical H1-2026 milk data was imported from Excel.

Excel daily quantity cells were converted into subscription/change behavior and then daily orders.

---

## 7. Important Milk Business Rules

Daily milk orders are generated from active subscription/draft-order state.

Subscription changes may include:

* Create
* Modify
* Pause
* Resume

Delivery fees are calculated using:

```text
delivery_fee_rules
```

Do not assume delivery fee is hard-coded.

Monthly invoices can include:

* Current month charges
* Delivery fee
* Previous dues
* Payments
* Closing unpaid dues

Previous unpaid balances must carry forward correctly.

Historical milk import should not silently overwrite live data.

---

## 8. Invoice / Payment Architecture

Invoices are generated monthly.

Typical invoice identifier:

```text
MILK-YYYYMM-ZONE-SERVICE-USER
```

Payments are allocated against invoices.

UPI Pay Now flow:

```text
Flutter
   ↓
Launch UPI application
   ↓
Receive UPI response
   ↓
payment_allocations
   ↓
upi.payment.verify event
   ↓
verification handler
   ↓
PaymentService::recordAndAllocate()
   ↓
invoice allocation
   ↓
payment.received
   ↓
notifications
```

UPI response from the device must not automatically be treated as confirmed money receipt unless verification rules are satisfied.

Possible payment allocation states include:

* initiated
* pending
* successful
* failed
* cancelled

Zone managers may manually verify pending UPI payments.

---

## 9. Order / Reconciliation Architecture

Important entities include:

```text
orders
order_items
vendor supplies
deliveries
reconciliation_reports
procurement_delivery_exceptions
```

Reconciliation compares expected procurement/order quantities against actual delivery/supply information.

Exceptions should be recorded rather than silently discarded.

---

## 10. Home Food

Home Food supports chef/workman-side menu publishing and customer ordering.

Important tables:

```text
food_menus
food_menu_today
food_preorders
```

`food_menu_today` includes concepts such as:

* planned_qty
* available_qty
* cutoff_time
* status

Chef workflow:

```text
My Jobs
→ My Services
→ Home Food
→ Add item
→ Broadcast
→ Pause / Stop
→ View orders
```

Customer workflow:

```text
Shop
→ Today's Home Food
→ Select item
→ Order
```

Home Food orders contain metadata identifying their source and chef/menu.

---

## 11. Zones

Dayli is zone-oriented.

Current primary zone:

```text
Zone ID: 1
Name: Kurnool Checkpost Zone
```

Users, services, workmen, vendors, deliveries and operational responsibilities may depend on zone.

Do not remove zone filtering unless explicitly required.

---

## 12. Notifications

Firebase Cloud Messaging is used.

Device tokens may exist for:

* Android
* Web

Important events include:

```text
payment.received
```

Other operational events can flow through Laravel queues/outbox handlers.

---

## 13. Outbox Pattern

Dayli uses outbox/event-style processing for operational jobs such as invoice reports and payment verification.

Examples:

```text
report.invoice.generate
upi.payment.verify
payment.received
```

Queued events should be processed by Redis/Laravel queue workers.

---

## 14. Authentication / Profile Gating

A user can have multiple roles.

Certain screens/features depend on:

* customer_profile_completed
* service_profile_completed
* role
* approved service
* zone

Do not simplify authorization to a single role check without checking existing middleware/business rules.

---

## 15. Development Principles

When modifying Dayli:

1. Preserve existing data relationships.
2. Check migrations/schema before assuming column names.
3. Preserve multi-role behavior.
4. Preserve zone filtering.
5. Avoid generating duplicate daily orders.
6. Do not mark UPI payment successful solely from an app-return response.
7. Keep invoice previous-dues carry-forward intact.
8. Use existing services/helpers instead of duplicating billing logic.
9. Prefer queued/outbox processing for asynchronous operational events.
10. Test Laravel API and Flutter behavior together when changing API contracts.

---

## 16. Main System Goal

Dayli should provide one integrated platform where customers can:

* shop
* manage recurring supplies
* hire/use local services
* receive deliveries
* order Home Food
* manage invoices/payments
* use the My Day assistant

while vendors, workmen, zone managers and administrators operate through their appropriate role-specific workflows.
