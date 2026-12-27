# Questions for the attorney

Not legal advice. Prepared to make a review quicker.

## What the product does
Record-keeping for private pools: picks, scores, standings. It never collects, holds or pays out pool or prize money. Pools are free with limited features. The plan is to sell a full version for one flat price, $19.99 per pool per season, the same whatever the pool's size or stakes. Entry amounts are off for everyone except the site's own admins until counsel approves.

## The main point
"Private, not gambling" is not safe wording. An entry fee, a prize and an uncertain result can be gambling under state law even among friends. The app does not claim otherwise.

## Ask
1. The paid version is the newest and largest question. Does charging a flat software fee to a manager whose pool also has an entry fee make the operator a paid participant in gambling? Social gambling exemptions often depend on nobody profiting. Would it help to bar entry amounts from any pool that bought the full version?
2. Stripe's help page names office pools as an example of prohibited gambling businesses. What should an application for written approval say, and is another payment company a better fit?
3. Can a public site offer entry amount and prize tracking at all, or should public pools be free only? (`allowFeeTracking: false` in `config.js` removes the feature everywhere.)
4. If it can stay: which states should be blocked, and is there an amount or pool size limit to enforce?
5. Does tracking fees expose the operator to promoting or facilitating gambling, in the operator's state or a player's?
6. Is the manager's checkbox at pool creation enough? It is stored with a time (`manager_agreed_at`).
7. Are the terms, limits of liability, and governing law sound? Should they add arbitration?
8. Privacy: which state laws apply, and is the under-13 approach (no accounts, adult enters a nickname) enough for COPPA?
9. Trademarks: the site avoids "March Madness", "Final Four", "Sweet Sixteen" and "Elite Eight", and uses team names only to say who is playing. Is the NCAA mention in the footer fine? Is the name "Seed Pool" clear to use?
10. Score data: can the public ESPN address be used, or is a licensed feed needed?
11. Which company should run this? An existing LLC, or a separate one so its risk does not reach other sites?
12. The site keeps an opt-in email list for news of new games. What do the emails need under CAN-SPAM and state law (postal address, unsubscribe link), and may anyone aged 13 to 17 be on the list?
13. Texas Attorney General Opinion DM-344 (RQ-763) looked at a paid computer service used for betting games. It said the operator's fee defeats the social gambling defense, for the players too, and that the operator likely promotes gambling if it knows about the betting. Penal Code 47.02(b), 47.03 and 47.04. Does that reach a $19.99 software price paid by a manager whose pool has entry fees, when this site records those fees? Does keeping entry amounts out of every pool that bought the full version solve it?
14. Competitors' terms (read December 26, 2026) include these, and ours do not yet: a liability cap, indemnity from managers, a refund policy, how terms change, rights to user content, and taxes. RunYourPool bans entry fees and prizes outright. OfficePoolStop limits them to $150 a player. Which should we copy?
15. Built December 26, 2026: full pools do not record entry amounts, prizes or who has settled up. The database enforces it (`006_no_money_in_full_pools.sql`). Is that enough to answer questions 1 and 13, or should full pools also be refused when the site knows the pool has an entry fee?
16. New draft clauses to check: refunds within 7 days if picks have not locked, buyers 18 or older, a cap of 12 months of payments or $100, managers covering claims from their own pools, taxes, posted content and changes to the terms. Governing law, court and the operator's name are still blank.
