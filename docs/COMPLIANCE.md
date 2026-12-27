# Compliance and launch file

Not legal advice. The site stays behind its password and out of search until every gate below is done.

## Launch gates
- [ ] Attorney has approved the terms, privacy notice and refund rule
- [ ] Operator name, contact email and governing state are filled in (`config.js`)
- [ ] Update 6 is running in the database, and a test suspension has been done and undone
- [ ] Practice pool finished, and its problems fixed
- [ ] Score sync tested on a finished date
- [ ] Payment company has approved the product in writing (only needed before selling the upgrade)
- [ ] The About page (`#about`, text in `js/legal.js`) shows the operator's name, address and email. It sits behind the site password with everything else. Then the password and `noindex` come off

## The five clauses, and where each one lives
| Clause | In the terms | Backed by |
| --- | --- | --- |
| Entertainment only, no gambling | "Entertainment only: no real-money wagering" | No money fields anywhere |
| No custody, commissioner control | "We never handle players' money", "The commissioner is in charge of the pool" | |
| Immediate suspension | "Suspension" | Site admin > Suspend or restore, with a record |
| No resale or profit | "No resale, no profit" | |
| Clickwrap, indemnity, disputes | "How you agree", "Commissioners answer for their pools", "No warranty, and limits", "Settling disputes with us" | Boxes start unticked. The database records version and time, and refuses anyone who has not accepted |

## Takedown procedure
1. A report arrives at the contact email, or an admin notices something. Save what was seen: who, which pool, when.
2. If it shows charging to play, betting, a business use or anything illegal, suspend first: Your name > Site admin > Suspend or restore. Use the pool's code, or the person's email if it is more than one pool. Aim for the same day.
3. Write a plain reason. The people affected see it, and it goes in the record.
4. If they ask for a review, answer within 5 working days. Restore with a reason if it was a mistake.
5. A second confirmed case by the same person means the account is suspended, not only the pool.
6. Do not read players' notes or names looking for problems beyond what a report needs.

## When payments are approved
Checkout needs its own unticked box, saved with version and time like the others:
> I am 18 or older. I am buying a software upgrade for one group for one season. Playing is free and this does not enter anyone in a pool. I will not use this software for gambling or to make a profit. I accept the terms of use and the refund rule.

Pack for the payment company:
- What it is: the description in `COPY-GUIDE.md`, word for word. Mention that Stripe's own guidance names office pools, and explain what is different: free to play, no prizes, no money fields, wagering banned, suspensions recorded.
- Price: $19.99, one time, per group, per season. No subscription.
- Delivery: switched on in the buyer's account right after payment. Nothing is shipped.
- Refunds: within 7 days if picks have not locked.
- Season: nearly all sales will fall in the few days from Sunday, March 14, 2027, when the teams are announced, to Thursday, March 18, when the men's first round starts (Friday, March 19 for the women's). Give them an expected number of sales and highest day.
- Card statement name: SEED POOL SCOREKEEPING (22 characters, Stripe's limit).
- Category: ask them to assign the software or digital goods code that fits. Do not pick one that hides what this is.
- Ask for the approval in writing before the first sale.
