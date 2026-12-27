# Questions for the attorney

Not legal advice. Prepared to make a review quicker.

## What the product does
Record-keeping for private pools: picks, scores, standings. It never collects, holds or pays out pool or prize money. Pools are free with limited features. The plan is to sell a full version per pool, per season: $15 for up to 40 entries, $39 for up to 80 and $79 above that. The price follows the number of entries, never the stakes. **Please check:** does a price that rises with the number of entries raise any concern that one flat price would not? Entry amounts are off for everyone except the site's own admins until counsel approves.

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
