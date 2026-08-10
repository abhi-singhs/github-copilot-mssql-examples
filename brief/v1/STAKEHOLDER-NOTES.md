# Stakeholder Notes

Raw notes captured during discovery workshops. **These have not been reconciled with
`BUSINESS-REQUIREMENT.md`.** They are transcribed as spoken, including where stakeholders
disagree with each other and with the signed-off requirement.

---

## Workshop 1 — Operations

**Attendees:** D. Marchetti (Head of Field Operations), two regional dispatchers
**Date:** 2026-02-03

> **DM:** The thing you have to understand about field work is that the van stock number is never
> right. A tech gets to site, the job needs a contactor, there's a contactor in the van — he fits
> it. He is not going to phone the office to ask whether the system thinks he has one. If the
> system says zero and he's holding one in his hand, the system is wrong, not him.
>
> So: he must always be able to record what he actually used. **Never block a consumption because
> stock says zero.** Let it go negative and we'll clean it up at the monthly count. Blocking him
> means he doesn't record it at all, and then we're back to the spreadsheet.

> **DM:** Reassignment happens constantly. Tech goes sick, job gets handed over mid-shift.
> Sometimes two techs are on the same job — a big chiller strip-down is a two-person task and both
> of them fit parts. I don't know how you'd record that. We currently just put it under whoever
> signs the card.

> **Dispatcher (NW):** The 48-hour thing is the big one for us. Techs finish at 17:00 and write
> their cards up in the van. Half of them do it that evening, half do it Monday morning. If the
> work order locks the second they mark it complete, we will lose parts data. We need a window —
> two working days feels right — where you can still add a line to a completed job.

> **DM:** Emergency call-outs sometimes get raised *after* the work is done. The tech goes, fixes
> it, and dispatch raises the paperwork the next morning. So a work order can be created with a
> completion time in the past.

---

## Workshop 2 — Finance

**Attendees:** R. Vale (Financial Controller), one finance analyst
**Date:** 2026-02-05

> **RV:** Stock cannot go negative. I want to be very clear about that. A negative stock balance
> is not a real-world state, it is a data error, and it will end up in the balance sheet. If the
> transaction would take on-hand below zero, reject it. Operations will tell you they need it —
> they don't, they need a stock adjustment process, which is a different thing.

> **RV:** Costing at "current unit cost" is wrong and I don't know who signed that off. If a part
> was fitted in March at £42 and the price goes to £61 in June, the March job cost £42. Forever.
> You must capture the cost **at the moment of consumption** and store it on the line. Otherwise
> every historical job silently re-prices itself every time purchasing renegotiates a contract,
> and my year-on-year comparisons are meaningless.

> **RV:** We use moving-average cost. Purchasing updates the average when a receipt lands. So the
> unit cost on a part changes over time — that's exactly why you have to snapshot it on the line.

> **Analyst:** Finance only reads. We should not have write access to anything in this module.
> Please don't give us a login that can update a table; I don't want to be the reason a number
> changed.

> **RV:** Audit records are kept for seven years. That's not negotiable, it's our retention policy
> and it's been through legal.

---

## Workshop 3 — Stock Control

**Attendees:** P. Nkemelu (Group Stock Controller)
**Date:** 2026-02-11

> **PN:** Returns are the gap in everything you've shown me. A tech takes a compressor to site,
> starts the job, finds the actual fault is a relay, and brings the compressor back. Today he
> crosses it off the card. In your system he's already recorded it as consumed. What then? You
> need a reversal, and the reversal has to put the stock back at the cost it left at, not at
> today's cost.

> **PN:** Compressors, motors and controllers are serialised. We track individual serial numbers
> for warranty claims — the manufacturer will not honour a claim without one. Consumables and
> fixings are not serialised. Nobody has asked you for serial tracking but you will be asked for it
> the moment the first warranty claim gets rejected.

> **PN:** Cable, refrigerant, and sealant are issued by length or weight. Cable is metres,
> refrigerant is kilograms. The job cards have decimals on them. I saw "quantity is a whole number"
> in the requirement — that will not work for a third of my catalogue.

> **PN:** Variance investigation is the whole reason we're doing this. I need to be able to say
> "this location was 40 units short in March, here is every movement that touched it". If all you
> store is a current on-hand number, I can't do that. I need the movements.

---

## Workshop 4 — IT / Support

**Attendees:** S. Kaur (Application Support Lead)
**Date:** 2026-02-12

> **SK:** Whatever you build, I have to support it at 02:00. When something fails I need to know
> which work order, which part, which technician, and what the actual error was. Right now the old
> procedure prints a message to the output and that message goes nowhere.

> **SK:** We have four regions but the techs cross regional boundaries all the time, especially in
> the Midlands where the boundary runs through a city. The "technicians can only draw from their
> own region's warehouse" rule will cause support calls on day one.

> **SK:** Everything in our estate is UTC in the database and rendered local in the UI. The
> requirement says "record the date the parts were consumed" — a date is not enough. A job that
> finishes at 23:40 on the 31st in one region is the 1st in another. I need a UTC timestamp.

> **SK:** The old `usp_ConsumeParts`? Don't ask. It works. Nobody touches it. If you rewrite it,
> the purchasing team's reversal job has to keep behaving *exactly* the same or their nightly run
> falls over and I get the call.

---

## Email — forwarded, unattributed

> Subject: RE: RE: FW: parts module — quick one
>
> ...also can we make sure the 18 month purge doesn't kill the audit trail, legal were very clear
> about the seven years. I assume that's fine as they're different tables? Someone should probably
> check.
>
> Thanks

---

## Note from the BA

I have transcribed the above as faithfully as I can. Where Operations and Finance disagree I have
not attempted to adjudicate — that is a decision for the steering group, which next meets after
this build is due to start.

*— L. Okonjo*
