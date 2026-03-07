# Contractor Dispatch Bridge

A Salesforce Field Service extension that creates a governed handshake layer between internal dispatchers and third-party contractors. It manages the full lifecycle of work offers — from creation and readiness validation through contractor response, exception handling, and performance tracking.

## Architecture

### Custom Objects

| Object | Purpose |
|--------|---------|
| `ContractorWorkOffer__c` | Core record linking a Service Appointment to a contractor Account. Tracks offer status, SLA deadlines, and readiness scores. |
| `ContractorOfferResponse__c` | Response history (Master-Detail to Work Offer). Records accept, decline, and counter-proposal actions. |
| `ContractorReadinessCheck__c` | Pre-dispatch validation results (Master-Detail to Work Offer). Checks skills, certifications, capacity, parts, permits, and access. |
| `ContractorException__c` | Exception intake for issues like missing parts, access problems, or scope mismatches. Tracks severity and blocker status. |
| `ContractorPerformanceSnapshot__c` | Periodic contractor metrics: acceptance rate, response time, schedule adherence, and a composite CSAT proxy score. |

### Offer Lifecycle State Machine

```
Draft -> Offered -> Viewed -> Accepted -> ScheduledInFSL -> InExecution -> Completed
                         \-> Declined                                  \-> CannotComplete
                         \-> CounterProposed -> Accepted / Declined
                         \-> ExceptionRaised -> Offered / Expired
              \-> Expired
```

### Apex Services

| Class | Role |
|-------|------|
| `ContractorWorkOfferService` | State machine enforcement. Create, send, accept, decline, counter-propose, approve/reject counters, expire, and reroute offers. |
| `ContractorReadinessService` | Runs a 6-dimension readiness check (skills, certifications, capacity, parts, permits, access) with weighted scoring. |
| `ContractorExceptionService` | Create, resolve, and escalate exceptions. Query active blockers. |
| `ContractorPerformanceService` | Generate performance snapshots for a contractor over a date range. Calculates acceptance rate, median response time, schedule adherence, cannot-complete rate, and CSAT proxy. |
| `ContractorFSLSchedulingService` | Transitions an Accepted offer into FSL by creating an `AssignedResource`, updating the Service Appointment schedule, and setting the offer to `ScheduledInFSL`. |
| `ContractorOfferExpirationBatch` | Schedulable + Batchable class that expires offers past their `RespondBy__c` deadline. Schedule hourly via Setup or Apex. |
| `ContractorPerformanceBatch` | Schedulable + Batchable class that generates performance snapshots for all contractor accounts. Defaults to last 30 days. |
| `ContractorOfferController` | `@AuraEnabled` controller for all LWC components. Handles Work Order context resolution, SA creation, offer creation, FSL scheduling, performance refresh, and delegates to service classes. |
| `ContractorDispatchException` | Custom exception class for domain-specific errors. |

### Lightning Web Components

| Component | Where to Use | Description |
|-----------|-------------|-------------|
| `contractorDispatchBridgePanel` | Work Order or Service Appointment record page | Main dispatcher panel. Shows offer status, SLA countdown timer, readiness checks, response history, active exceptions, and dispatcher action buttons (create offer, approve/reject counter, schedule in FSL, create exception, reroute to new contractor). On Work Order pages, automatically resolves child Service Appointments. |
| `contractorWorkIntake` | Experience Cloud page | Contractor-facing portal. Displays work offers with filter tabs, job pack modal (work order details, required products, attachments), and accept/decline/counter/exception modals. |
| `contractorPerformanceDashboard` | Account record page | Performance metrics tiles showing acceptance rate, median response time, schedule adherence, CSAT proxy, and period totals. Includes a refresh button to regenerate the snapshot on demand. |
| `contractorReadinessChecklist` | Child component | 6-item pass/fail/unknown checklist rendered from a readiness check record. |
| `contractorExceptionList` | Child component | Severity-coded exception display with blocker status badges. |
| `contractorWorkOfferCard` | Child component | Reusable offer summary card with status, contractor, and risk indicators. |

## Prerequisites

- Salesforce org with **Field Service** enabled
- `sf` CLI v2 installed
- System Administrator profile or equivalent permissions

## Deployment

### 1. Authenticate to your org

```bash
sf org login web -a my-org
```

### 2. Deploy all metadata

```bash
sf project deploy start -o my-org --wait 10
```

### 3. Assign a permission set

Assign the appropriate permission set to each user:

```bash
# For admins / system administrators
sf org assign permset --name Contractor_Dispatch_Bridge_Admin -o my-org

# For internal dispatchers / schedulers
sf org assign permset --name Contractor_Dispatch_Bridge_Dispatcher -o my-org

# For external contractor portal users
sf org assign permset --name Contractor_Dispatch_Bridge_Contractor -o my-org
```

### 4. Run tests to verify

```bash
sf apex run test --class-names ContractorWorkOfferServiceTest ContractorExceptionServiceTest ContractorOfferControllerTest -o my-org --wait 5
```

## Permission Sets

| Permission Set | Audience | Access Level |
|---------------|----------|-------------|
| **Contractor Dispatch Bridge - Admin** | System Admins | Full CRUD + ModifyAll on all 5 objects. All field access. All Apex classes. |
| **Contractor Dispatch Bridge - Dispatcher** | Internal dispatchers, schedulers | Full CRUD + ViewAll on all 5 objects. All field access. All Apex classes. |
| **Contractor Dispatch Bridge - Contractor** | External contractor portal users | Read-only on Work Offers and Readiness Checks. Create on Offer Responses and Exceptions. No access to Performance Snapshots. |

## Page Setup

### Dispatcher Panel (Work Order or Service Appointment)

1. Navigate to a **Work Order** or **Service Appointment** record
2. Click the gear icon and select **Edit Page**
3. Drag **Contractor Dispatch Bridge Panel** onto the page layout (recommended: add as a tab in the record detail area)
4. Save and activate the page

On Work Order pages, the panel automatically detects child Service Appointments. If multiple SAs exist, a dropdown lets you switch between them. If no SA exists, a "Create Service Appointment" button appears.

### Performance Dashboard (Account)

1. Navigate to a contractor **Account** record
2. Click the gear icon and select **Edit Page**
3. Drag **Contractor Performance Dashboard** onto the page layout
4. Save and activate

### Contractor Portal (Experience Cloud)

1. In your Experience Cloud site builder, add the **Contractor Work Intake** component to a page
2. Configure the `contractorAccountId` property — set it dynamically from the logged-in user's associated Account ID
3. Publish the site

## Usage

### Creating and Sending a Work Offer

Work offers are created programmatically via Apex. Example from an Apex script, Flow, or trigger:

```apex
// Create a draft offer with a 24-hour response deadline
ContractorWorkOffer__c offer = ContractorWorkOfferService.createOffer(
    serviceAppointmentId,
    contractorAccountId,
    DateTime.now().addHours(24)  // respondBy deadline
);

// Send the offer to the contractor
ContractorWorkOfferService.sendOffer(offer.Id);
```

This automatically runs a readiness check and sets the offer status to `Offered`.

### Contractor Response Flow

Once a contractor views the offer in the portal (`contractorWorkIntake`), they can:

- **Accept** — Offer moves to `Accepted` status
- **Decline** — Requires a reason (NoCapacity, Scheduling, SkillsMismatch, TooFar, Other) and optional detail
- **Counter-Propose** — Suggest alternative start/end times and crew

### Dispatcher Actions

From the `contractorDispatchBridgePanel` on a Work Order or SA page, dispatchers can:

- **Create Offer** — Opens a modal to select a contractor account and response deadline, then creates and sends the offer
- **Approve Counter-Proposal** — Accepts the contractor's proposed times, moves offer to `Accepted`
- **Reject Counter-Proposal** — Re-issues the offer with an incremented version number
- **Schedule in FSL** — Creates an `AssignedResource` linking the proposed `ServiceResource` to the SA, sets scheduled times, and updates the SA status to `Scheduled`
- **Create Exception** — Opens a modal to log a blocker with type (parts, access, permit, capacity, scope mismatch, safety, other), severity, and SLA impact
- **Reroute** — Opens a modal to pick a new contractor account, expires the current offer, and creates a new one

### Scheduling Offer Expiration

Schedule the expiration batch to run hourly (or at your preferred frequency):

```apex
// Run every hour
System.schedule('Contractor Offer Expiration', '0 0 * * * ?', new ContractorOfferExpirationBatch());
```

This expires any offers in `Offered` or `Viewed` status that are past their `RespondBy__c` deadline.

### Scheduling Performance Snapshots

Schedule the performance batch to run nightly:

```apex
// Run daily at 2 AM
System.schedule('Contractor Performance Snapshots', '0 0 2 * * ?', new ContractorPerformanceBatch());
```

This generates a snapshot for every contractor account that has at least one work offer, covering the last 30 days by default.

### Generating Performance Snapshots

```apex
ContractorPerformanceSnapshot__c snapshot = ContractorPerformanceService.generateSnapshot(
    contractorAccountId,
    Date.today().addDays(-30),  // period start
    Date.today()                // period end
);
```

This calculates and inserts a snapshot with acceptance rate, median response time, schedule adherence, cannot-complete rate, exception count, and a 0-5 CSAT proxy score.

## Test Classes

| Test Class | Coverage |
|-----------|----------|
| `ContractorWorkOfferServiceTest` | State machine transitions, create/send/accept/decline/counter/approve/reject/expire/reroute |
| `ContractorExceptionServiceTest` | Exception creation, resolution, escalation, active exception queries |
| `ContractorOfferControllerTest` | All controller methods including Work Order context resolution, SA creation, create-and-send offer, FSL scheduling, performance refresh, and account search |
| `ContractorOfferExpirationBatchTest` | Batch expiration of overdue offers, scheduled job creation |
| `ContractorFSLSchedulingServiceTest` | FSL scheduling with/without ServiceResource, validation of non-Accepted status |
| `ContractorPerformanceBatchTest` | Batch snapshot generation, custom period support, scheduled job creation |
| `ContractorDispatchTestDataFactory` | Shared test data factory for Account, WorkOrder, ServiceAppointment, and Work Offer creation |

## Project Structure

```
contractor-dispatch-bridge/
├── force-app/main/default/
│   ├── classes/
│   │   ├── ContractorOfferController.cls          # LWC controller
│   │   ├── ContractorWorkOfferService.cls         # Offer state machine
│   │   ├── ContractorReadinessService.cls         # Readiness checks
│   │   ├── ContractorExceptionService.cls         # Exception management
│   │   ├── ContractorPerformanceService.cls       # Performance snapshots
│   │   ├── ContractorFSLSchedulingService.cls     # FSL scheduling integration
│   │   ├── ContractorOfferExpirationBatch.cls     # Scheduled offer expiration
│   │   ├── ContractorPerformanceBatch.cls         # Scheduled performance snapshots
│   │   ├── ContractorDispatchException.cls        # Custom exception
│   │   ├── ContractorDispatchTestDataFactory.cls  # Test data factory
│   │   └── *Test.cls                              # Test classes
│   ├── lwc/
│   │   ├── contractorDispatchBridgePanel/         # Dispatcher panel
│   │   ├── contractorWorkIntake/                  # Contractor portal
│   │   ├── contractorPerformanceDashboard/        # Account metrics
│   │   ├── contractorReadinessChecklist/          # Readiness child
│   │   ├── contractorExceptionList/               # Exception child
│   │   └── contractorWorkOfferCard/               # Offer card child
│   ├── objects/
│   │   ├── ContractorWorkOffer__c/
│   │   ├── ContractorOfferResponse__c/
│   │   ├── ContractorReadinessCheck__c/
│   │   ├── ContractorException__c/
│   │   └── ContractorPerformanceSnapshot__c/
│   ├── permissionsets/
│   │   ├── Contractor_Dispatch_Bridge_Admin.permissionset-meta.xml
│   │   ├── Contractor_Dispatch_Bridge_Dispatcher.permissionset-meta.xml
│   │   └── Contractor_Dispatch_Bridge_Contractor.permissionset-meta.xml
│   └── tabs/
└── sfdx-project.json
```
