# DAYLI CURRENT STATUS

Last updated: 2026-08-21

## Working

### Core Platform

* Laravel API running
* Flutter Android application running
* Flutter web development available
* MySQL database operational
* Redis queue infrastructure available
* Role-based application structure working
* Zone 1 / Kurnool Checkpost configuration active

### Milk System

* Historical H1-2026 milk import implemented
* Subscriptions/draft-order based daily order generation implemented
* Daily orders and order items implemented
* Vendor supply flow implemented
* Reconciliation infrastructure implemented
* Monthly invoice generation implemented
* Previous dues logic implemented
* Delivery fee rules restored
* Invoice report/outbox infrastructure implemented

### Notifications

* Firebase device tokens supported
* Android/Web token handling added
* `payment.received` notification/event flow tested

### Services

Service architecture migrated to:

```text
services
→ service_variants
→ vendor_zone_services / workman_zone_services
```

Milk Delivery service approval flow exists.

### My Day

My Day assistant includes multiple information categories and Panchang integration.

### Home Food

Chef menu publishing and customer Home Food ordering workflow implemented.

### APK

Release APK has successfully built and installed on Android test device.

---

# Active Work

## UPI Pay Now

Current target flow:

```text
User selects Pay Now
→ UPI app opens
→ response captured
→ payment attempt stored
→ verification event queued
→ payment verified
→ allocation performed
→ invoice updated
→ notification generated
```

Database table:

```text
payment_allocations
```

Important fields include:

* user_id
* invoice_id
* amount
* payment_reference
* upi_transaction_id
* response_code
* status
* raw_response
* payment_id
* completed_at

Current requirement:

Pending UPI verification rows must be visible to the Zone Manager.

Zone Manager should be able to manually verify an eligible payment and mark it successful.

---

# Known Problems / Bugs

## 1. Historical / July Milk Data Consistency

July sheet data and previously generated database orders were found to contain mismatches.

A previous comparison found combinations where Excel quantities/dates differed from generated database orders.

Before destructive regeneration:

* verify target date range
* backup database
* delete only intended generated orders/order_items
* regenerate from authoritative sheet
* rerun affected invoices/reports

---

## 2. Outbox / Zone Manager Historical Issues

Past issues included invalid `zone_manager_id` references and assumptions about nonexistent user columns.

Do not assume:

```text
users.status
```

exists without checking the current schema.

---

## 3. UPI Verification

A UPI application returning a submitted/result response does not necessarily mean the payment has been financially verified.

Pending verification must remain pending until automatic or manual verification confirms it.

---

## 4. Flutter Web

Some Android-specific integrations can throw unsupported/missing-plugin errors on Flutter Web.

Examples encountered:

* My Day Android channel methods
* quick actions

Platform checks must remain in place.

---

# Current Priorities

1. Complete UPI payment verification flow.
2. Complete Zone Manager pending-UPI verification screen/actions.
3. Verify automatic invoice allocation after successful payment verification.
4. Verify `payment.received` notifications end-to-end.
5. Reconcile July milk sheet against database before regenerating affected orders.
6. Regenerate affected invoices/outbox reports only after order data is correct.
7. Continue testing Android release build against production-like Laravel API.

---

# AI Instructions

Before modifying anything:

1. Inspect the actual current code.
2. Inspect relevant migration/schema.
3. Search for existing service/helper before creating new logic.
4. Trace API → service → database → event/queue → Flutter.
5. Do not assume this status document is more current than the source code.
6. If code and this document conflict, identify the conflict before changing behavior.
