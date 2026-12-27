// Record, conference, NET rank and quadrant records for the 2026 teams, as they stood on selection day.
// Records: published brackets. NET and quadrants: Warren Nolan's copy of the NCAA team sheets, dated April 6, with every
// tournament game taken back out so a practice pool gives nothing away. The NET rank itself is the season's last one.
// Name | record | conference | NET | Q1 | Q2 | Q3 | Q4
const read = s => Object.fromEntries(s.trim().split('\n').map(l => { const [n, rec, conf, net, ...q] = l.split('|'); return [n, { rec, conf, net: +net, q }]; }));
export const details2026 = read(`
Duke|32-2|ACC|1|17-2|6-0|2-0|7-0
UConn|29-5|BE|10|7-3|11-1|6-1|5-0
Michigan St.|25-7|B10|11|10-6|4-1|7-0|4-0
Kansas|23-10|B12|21|9-9|7-1|4-0|3-0
St. John's|28-6|BE|16|5-5|11-0|9-1|3-0
Louisville|23-10|ACC|17|8-10|4-0|4-0|7-0
UCLA|23-11|B10|30|5-8|5-3|6-0|7-0
Ohio St.|21-12|B10|29|5-11|4-1|6-0|6-0
TCU|22-11|B12|39|6-7|7-2|2-1|7-1
UCF|21-11|B12|51|5-8|6-3|4-0|6-0
South Florida|25-8|AAC|45|2-3|6-2|7-3|9-0
Northern Iowa|23-12|MVC|72|0-2|4-5|7-5|11-0
Cal Baptist|25-8|WAC|98|0-1|2-4|5-3|18-0
North Dakota St.|27-7|SUM|114|0-0|0-1|5-4|19-2
Furman|22-12|SOC|186|0-1|0-2|5-5|14-4
Siena|23-11|MAAC|183|0-1|0-0|2-6|21-4
Florida|26-7|SEC|4|12-6|6-1|3-0|5-0
Houston|28-6|B12|5|10-6|9-0|3-0|6-0
Illinois|24-8|B10|8|7-8|5-0|7-0|5-0
Nebraska|26-6|B10|14|9-6|6-0|5-0|6-0
Vanderbilt|26-8|SEC|13|10-7|7-1|3-0|6-0
North Carolina|24-8|ACC|24|6-8|5-0|8-0|5-0
Saint Mary's|27-5|WCC|22|1-4|8-1|10-0|7-0
Clemson|24-10|ACC|34|6-6|7-4|4-0|7-0
Iowa|21-12|B10|27|5-9|4-1|6-2|6-0
Texas A&M|21-11|SEC|44|5-8|4-3|4-0|8-0
VCU|27-7|A10|43|2-4|5-3|9-0|11-0
McNeese|28-5|SLC|56|0-2|2-2|8-0|16-1
Troy|22-11|SBC|125|1-0|2-1|4-7|13-3
Penn|18-11|IVY|139|0-2|1-4|6-3|10-2
Idaho|21-14|BSKY|145|0-0|0-3|9-8|9-3
Prairie View|18-17|SWAC|300|0-3|0-2|0-1|14-11
Arizona|32-2|B12|3|16-2|8-0|1-0|7-0
Purdue|27-8|B10|9|11-8|6-0|7-0|3-0
Gonzaga|30-3|WCC|7|7-2|4-0|11-1|8-0
Arkansas|26-8|SEC|15|8-8|8-0|4-0|6-0
Wisconsin|24-10|B10|25|9-8|4-1|5-1|6-0
BYU|23-11|B12|23|7-10|8-1|3-0|5-0
Miami (FL)|25-8|ACC|32|6-6|6-2|3-0|10-0
Villanova|24-8|BE|35|2-6|8-1|9-1|5-0
Utah St.|28-6|MWC|26|4-4|9-1|9-1|5-0
Missouri|20-12|SEC|58|5-7|4-5|3-0|8-0
Texas|18-14|SEC|42|6-9|1-4|3-1|7-0
High Point|30-4|BSO|75|0-0|0-2|5-2|22-0
Hawaii|24-8|BW|101|0-0|0-4|8-2|14-2
Kennesaw St.|21-13|CUSA|155|0-1|0-3|6-5|12-4
Queens (N.C.)|21-13|ASUN|189|0-5|0-1|2-3|18-4
Long Island|24-10|NEC|198|0-2|0-2|1-3|23-3
Michigan|31-3|B10|2|17-3|5-0|6-0|3-0
Iowa St.|27-7|B12|6|8-7|10-0|2-0|7-0
Virginia|29-5|ACC|12|8-4|9-1|5-0|7-0
Alabama|23-9|SEC|18|7-7|9-2|5-0|2-0
Texas Tech|22-10|B12|19|7-9|5-1|7-0|3-0
Tennessee|22-11|SEC|20|6-10|6-1|3-0|7-0
Kentucky|21-13|SEC|28|5-11|7-2|3-0|6-0
Georgia|22-10|SEC|33|6-7|6-2|1-1|9-0
Saint Louis|28-5|A10|31|2-1|6-3|6-1|13-0
Santa Clara|26-8|WCC|40|2-6|6-1|10-0|7-1
Miami (OH)|31-1|MAC|64|0-0|3-0|10-0|15-1
Akron|29-5|MAC|54|0-2|0-2|11-1|16-0
Hofstra|24-10|CAA|88|0-1|2-2|10-4|10-3
Wright St.|23-11|HOR|127|0-1|0-2|5-6|16-2
Tennessee St.|23-9|OVC|172|0-2|1-0|3-1|16-6
Howard|23-10|MEAC|203|0-2|1-2|1-0|17-6`);
export const details2026w = read(`
UConn|34-0|BE|1|9-0|5-0|7-0|13-0
Vanderbilt|27-4|SEC|7|8-4|6-0|5-0|8-0
Ohio St.|26-7|B10|15|9-7|4-0|1-0|12-0
North Carolina|26-7|ACC|19|4-6|9-1|3-0|10-0
Maryland|23-8|B10|14|6-8|2-0|3-0|12-0
Notre Dame|22-10|ACC|21|6-7|4-3|3-0|9-0
Illinois|21-11|B10|30|3-10|2-0|6-1|10-0
Iowa St.|22-9|B12|33|2-3|6-5|1-1|13-0
Syracuse|23-8|ACC|39|1-7|6-1|3-0|13-0
Colorado|22-11|B12|46|2-5|6-3|3-2|11-1
Fairfield|28-4|MAAC|53|2-2|0-0|3-1|23-1
Murray St.|31-3|MVC|88|0-2|1-0|2-1|27-0
Western Illinois|26-5|OVC|90|0-1|0-0|3-0|20-4
Howard|26-7|MEAC|154|0-2|1-1|1-1|24-3
High Point|27-5|BSO|142|0-0|0-1|2-0|23-4
UTSA|18-15|AAC|114|0-2|2-2|1-4|14-7
South Carolina|31-3|SEC|3|12-3|7-0|3-0|9-0
Iowa|26-6|B10|10|10-6|6-0|3-0|7-0
TCU|29-5|B12|12|4-3|10-2|1-0|14-0
Oklahoma|24-7|SEC|13|5-7|5-0|3-0|11-0
Michigan St.|22-8|B10|17|5-7|5-0|1-1|11-0
Washington|21-10|B10|25|6-7|2-3|2-0|11-0
Georgia|22-9|SEC|34|3-8|2-1|6-0|11-0
Clemson|21-11|ACC|41|2-10|4-1|1-0|14-0
USC|17-13|B10|22|5-12|2-0|2-1|8-0
Virginia|19-11|ACC|36|3-5|2-5|3-0|11-1
South Dakota St.|27-6|SUM|42|0-3|4-2|5-1|18-0
Colorado St.|27-7|MWC|70|0-0|1-2|3-4|22-1
Idaho|29-5|BSKY|99|0-0|0-2|2-0|25-3
UC San Diego|24-8|BW|112|0-1|1-0|2-1|20-6
Fairleigh Dickinson|30-4|NEC|130|0-1|0-1|0-0|28-2
Southern|19-13|SWAC|215|0-6|0-0|1-0|16-7
UCLA|31-1|B10|2|19-1|1-0|5-0|6-0
LSU|27-5|SEC|5|8-5|4-0|3-0|12-0
Duke|24-8|ACC|8|8-7|6-1|2-0|8-0
Minnesota|22-8|B10|9|5-7|2-1|6-0|9-0
Ole Miss|23-11|SEC|20|5-8|3-2|4-1|11-0
Baylor|24-8|B12|32|3-6|6-2|4-0|11-0
Texas Tech|25-7|B12|31|3-1|5-6|3-0|14-0
Oklahoma St.|23-9|B12|29|1-3|6-5|5-1|10-0
Princeton|26-3|IVY|38|1-1|5-1|6-1|14-0
Villanova|25-7|BE|35|2-3|2-3|5-1|16-0
Nebraska|18-12|B10|28|1-10|4-1|2-1|11-0
Gonzaga|24-9|WCC|61|0-0|1-5|5-3|18-1
Green Bay|25-8|HOR|97|0-2|1-2|0-1|23-3
Charleston|27-5|CAA|101|0-0|0-1|2-0|23-4
Jacksonville|24-8|ASUN|137|0-2|1-1|1-1|20-4
Cal Baptist|23-10|WAC|118|0-1|0-1|2-2|21-6
Texas|31-3|SEC|4|14-3|5-0|4-0|8-0
Michigan|25-6|B10|6|9-6|4-0|4-0|8-0
Louisville|27-7|ACC|11|8-6|6-1|1-0|12-0
West Virginia|27-6|B12|18|3-3|10-3|3-0|11-0
Kentucky|23-10|SEC|16|5-9|2-1|8-0|8-0
Alabama|23-10|SEC|27|5-8|4-1|4-1|10-0
NC State|20-10|ACC|26|3-9|5-1|4-0|8-0
Oregon|22-12|B10|24|3-9|3-2|4-1|12-0
Virginia Tech|23-9|ACC|40|3-6|4-2|5-1|11-0
Tennessee|16-13|SEC|23|5-11|1-1|2-1|8-0
Rhode Island|28-4|A10|49|1-1|3-1|4-0|19-2
James Madison|26-8|SBC|45|0-2|1-2|6-3|19-1
Miami (OH)|28-6|MAC|75|0-0|1-2|3-1|22-3
Vermont|27-7|AE|81|0-1|0-0|2-1|23-5
Holy Cross|23-9|PAT|148|0-1|0-2|2-1|21-5
Missouri St.|22-12|CUSA|115|0-0|0-2|2-2|20-8`);
