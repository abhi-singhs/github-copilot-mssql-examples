# Meridian Field Services — Work Order & Parts Consumption

**Document:** MFS-BRD-2026-014
**Version:** 1.0 (draft — circulated for build estimation)
**Author:** L. Okonjo, Business Analyst
**Status:** Approved to build *(signed off by Operations; Finance sign-off pending)*

---

> **Read this first.** This document is a realistic business requirement, which means it is
> incomplete in places and contradicts itself in others. That is not a mistake in the exercise —
> it *is* the exercise. Your first deliverable is to find the gaps and conflicts, not to quietly
> paper over them. See `challenges/01-requirement-analysis.md`.

---

## 1. Background

Meridian Field Services (MFS) is a mid-sized field-maintenance contractor. We service commercial
HVAC, refrigeration, and building-automation equipment across four operating regions. We employ
roughly 180 field technicians. Each technician drives a van that carries a working stock of spare
parts; larger or slower-moving parts are held at one of six regional warehouses.

Today, parts consumption is recorded on paper job cards, keyed into a spreadsheet by regional
admins, and reconciled against the finance system monthly. The reconciliation takes four days and
is usually wrong. In FY25 we wrote off £310,000 of stock variance that nobody could explain.

We are replacing the spreadsheet with a proper **Work Order & Parts Consumption** module backed
by SQL Server.

## 2. Scope

**In scope**

- Creating and maintaining work orders against customer service sites
- Assigning work orders to technicians
- Recording parts consumed against a work order, from van stock or warehouse stock
- Maintaining accurate part stock levels per stocking location
- Costing consumed parts so Finance can charge them to the job
- A full audit trail of who changed what and when
- Reporting: parts consumed per work order, per technician, per region, per period

**Out of scope**

- Purchasing and goods-receipt (a separate system feeds us stock replenishments)
- Customer invoicing (we hand costed work orders to Finance; they invoice)
- Technician scheduling and route optimisation
- Mobile application UI (we are building the database and its programmable interface only)

## 3. Actors

| Actor | Description |
| --- | --- |
| Field Technician | Executes work orders, consumes parts, records what was used |
| Regional Dispatcher | Creates work orders, assigns them to technicians |
| Stock Controller | Adjusts stock, transfers between locations, investigates variance |
| Finance Analyst | Reads costed consumption; never writes |
| System / Integration | Nightly replenishment feed from the purchasing system |

## 4. Functional requirements

### 4.1 Work orders

**FR-01** A work order is raised against exactly one customer service site.

**FR-02** Every work order has a unique, human-readable work order number in the format
`WO-<region code>-<6 digit sequence>`, for example `WO-NW-004182`.

**FR-03** A work order is assigned to a technician. Dispatchers may reassign a work order to a
different technician at any point before it is completed.

**FR-04** A work order moves through the following statuses:

```
Draft → Scheduled → In Progress → Completed → Closed
```

A work order may be `Cancelled` from any status before `Completed`.

**FR-05** A work order carries a priority: `Low`, `Normal`, `High`, `Emergency`.

**FR-06** A work order records the scheduled start, the actual start, and the completion time.

**FR-07** Once a technician records the parts they used and marks the work order complete, the
work order is **closed** and becomes read-only. No further changes are permitted.

**FR-08** Work order records are purged after 18 months to keep the operational database small.

### 4.2 Parts and stock

**FR-09** A part has a unique part number, a description, a unit of measure, and a unit cost.

**FR-10** Stock is held at stocking locations. A stocking location is either a **warehouse** or a
**technician's van**. Every technician has exactly one van.

**FR-11** The system tracks quantity on hand per part per stocking location.

**FR-12** Each part has a reorder point per location. When on-hand quantity falls below the reorder
point, the part appears on a replenishment report.

**FR-13** Parts are identified by part number. Part numbers are alphanumeric, up to 20 characters,
and are **not** case-sensitive — `hv-1120` and `HV-1120` are the same part.

### 4.3 Parts consumption

**FR-14** A technician records the parts consumed against a work order. Each consumption line
records the part, the quantity, and the stocking location the part came from.

**FR-15** Recording a consumption line must decrement the on-hand quantity at that stocking
location by the quantity consumed.

**FR-16** Quantity consumed is a **whole number of units**. You cannot consume half a part.

**FR-17** Consumed parts are costed at the part's **current unit cost** so the work order always
reflects up-to-date pricing.

**FR-18** The total parts cost of a work order is the sum of its consumption lines.

**FR-19** A technician may only consume parts from their own van, or from a warehouse in their own
region.

**FR-20** The system must record the date the parts were consumed.

### 4.4 Reporting

**FR-21** Parts consumed by work order, showing part number, description, quantity, unit cost, and
line total.

**FR-22** Parts consumption by technician for a date range, to spot outliers.

**FR-23** Current stock position by location, flagging anything below its reorder point.

**FR-24** Stock variance: expected on-hand versus counted on-hand, per location, per period.

## 5. Business rules

**BR-01** A work order cannot be completed while it has no assigned technician.

**BR-02** A part that has been discontinued cannot be consumed, but historical consumption of that
part must remain visible in reporting.

**BR-03** A consumption line cannot reference a work order that is `Cancelled`.

**BR-04** Stock on hand is authoritative. The nightly replenishment feed adds to it; consumption
subtracts from it.

**BR-05** Consumption must be atomic: either the stock is decremented and the line is written, or
neither happens.

## 6. Volumes

| Measure | Current | 3-year projection |
| --- | --- | --- |
| Technicians | 180 | 400 |
| Work orders per year | 240,000 | 600,000 |
| Consumption lines per year | 1,100,000 | 2,800,000 |
| Distinct parts | 14,000 | 22,000 |
| Stocking locations | 186 | 406 |

Reporting queries run against the full history, not just the current period.

## 7. Existing assets

The purchasing system already calls a stored procedure named `usp_ConsumeParts` when it needs to
reverse a shipment. **That procedure exists today and its signature and behaviour cannot change** —
other systems depend on it. It is included in this repository at
`starter/legacy/usp_ConsumeParts_Legacy.sql`. It is, by common consent, not good code.

## 8. Open items

The following were raised in workshops and have not been resolved. They are recorded here for
completeness and are **not** blocking the build.

- Ops would like technicians to be able to record parts they used but did not have on the van
- Finance mentioned something about "moving average cost" — needs a follow-up session
- Someone asked what happens if a part is fitted and then removed again on the same visit
- Regional reporting boundaries may change in FY27

---

## Appendix A — Sample job card (as recorded today)

```
JOB CARD                          MERIDIAN FIELD SERVICES
Work order .... WO-NW-004182      Date .......... 14/03/2026
Site .......... Kestrel Retail Park, Unit 7
Technician .... T. Abara (EMP-0417)
Fault ......... Condenser fan not starting; unit tripping on overload

PARTS USED
  HV-1120   Fan motor 1/3 HP 240V              1
  HV-0034   Contactor 25A 3-pole               1
  CB-2200   Flexible cable 3-core 1.5mm        2.5   <- metres
  MS-0001   Assorted fixings pack              1

Completed .... 16:40      Signed .... T.Abara
```
