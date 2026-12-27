// The 2026 field and every result, used for practice pools and for testing.
import { resultsFromScores, REGION_LETTERS, participants, gamesInRound, gameId, winChance, rng } from './engine.js';
import { details2026 } from './details-2026.js';
const R = {
  East: ['Duke','UConn','Michigan St.','Kansas',"St. John's",'Louisville','UCLA','Ohio St.','TCU','UCF','South Florida','Northern Iowa','Cal Baptist','North Dakota St.','Furman','Siena'],
  South: ['Florida','Houston','Illinois','Nebraska','Vanderbilt','North Carolina',"Saint Mary's",'Clemson','Iowa','Texas A&M','VCU','McNeese','Troy','Penn','Idaho','Prairie View'],
  West: ['Arizona','Purdue','Gonzaga','Arkansas','Wisconsin','BYU','Miami (FL)','Villanova','Utah St.','Missouri','Texas','High Point','Hawaii','Kennesaw St.','Queens (N.C.)','Long Island'],
  Midwest: ['Michigan','Iowa St.','Virginia','Alabama','Texas Tech','Tennessee','Kentucky','Georgia','Saint Louis','Santa Clara','Miami (OH)','Akron','Hofstra','Wright St.','Tennessee St.','Howard']
};
const WAS = { B16: 'PV/Lehigh', C11: 'Texas/NC State', D11: 'Miami (OH)/SMU', D16: 'UMBC/Howard' };
const field = {};
Object.values(R).forEach((t, i) => t.forEach((n, s) => { const k = REGION_LETTERS[i] + (s + 1); field[k] = { n, ...details2026[n] }; if (WAS[k]) field[k].was = WAS[k]; }));
const G = `Duke 71 Siena 65|TCU 66 Ohio St. 64|St. John's 77 Northern Iowa 53|Kansas 68 Cal Baptist 60|Louisville 83 South Florida 79|Michigan St. 92 North Dakota St. 67|UCLA 75 UCF 71|UConn 82 Furman 71
Florida 114 Prairie View 55|Iowa 67 Clemson 61|Vanderbilt 78 McNeese 68|Nebraska 76 Troy 47|VCU 82 North Carolina 78|Illinois 105 Penn 70|Texas A&M 63 Saint Mary's 50|Houston 78 Idaho 47
Arizona 92 Long Island 58|Utah St. 86 Villanova 76|High Point 83 Wisconsin 82|Arkansas 97 Hawaii 78|Texas 79 BYU 71|Gonzaga 73 Kennesaw St. 64|Miami (FL) 80 Missouri 66|Purdue 104 Queens (N.C.) 69
Michigan 101 Howard 80|Saint Louis 102 Georgia 77|Texas Tech 91 Akron 71|Alabama 87 Hofstra 69|Virginia 82 Wright St. 73|Tennessee 78 Miami (OH) 56|Kentucky 89 Santa Clara 84|Iowa St. 108 Tennessee St. 74
Duke 81 TCU 58|St. John's 67 Kansas 65|Michigan St. 77 Louisville 69|UConn 73 UCLA 57|Iowa 73 Florida 72|Nebraska 74 Vanderbilt 72|Illinois 76 VCU 55|Houston 88 Texas A&M 57
Arizona 78 Utah St. 66|Arkansas 94 High Point 88|Texas 74 Gonzaga 68|Purdue 79 Miami (FL) 69|Michigan 95 Saint Louis 72|Iowa St. 82 Kentucky 63|Tennessee 79 Virginia 72|Alabama 90 Texas Tech 65
Duke 80 St. John's 75|UConn 67 Michigan St. 63|Iowa 77 Nebraska 71|Illinois 65 Houston 55|Arizona 109 Arkansas 88|Purdue 79 Texas 77|Michigan 90 Alabama 77|Tennessee 76 Iowa St. 62
UConn 73 Duke 72|Illinois 71 Iowa 59|Arizona 79 Purdue 64|Michigan 95 Tennessee 62|UConn 71 Illinois 62|Michigan 91 Arizona 73|Michigan 69 UConn 63`
  .split(/[|\n]/).map(g => { const m = g.match(/^(.+) (\d+) (.+) (\d+)$/); return [m[1], +m[2], m[3], +m[4]]; });
export const season2026 = { id: '2026', label: 'Practice: 2026 men’s teams, real results', year: 2026, practice: true, locksAt: '2026-03-19T15:00:00Z', regions: Object.keys(R), field, results: resultsFromScores(field, G).results };
export const season2027 = { id: '2027', label: 'Men’s 2027 tournament', year: 2027, practice: false, regions: ['East', 'South', 'West', 'Midwest'], field: null, results: {}, fieldDate: '2027-03-14', locksAt: '2027-03-18T15:00:00Z' };

/** Invented results: better seeds win about as often as they really do, upsets included. */
export function madeUpResults(rounds, seed) {
  const r = rng(seed), res = {};
  for (let k = 1; k <= rounds; k++) for (let i = 0; i < gamesInRound(k); i++) {
    const [a, b] = participants(res, k, i), w = r() < winChance(a, b) ? a : b, ls = 55 + Math.floor(r() * 22);
    res[gameId(k, i)] = { w, l: w === a ? b : a, ws: ls + 1 + Math.floor(r() * 18), ls };
  }
  return res;
}
export const seasonTest = { ...season2026, id: '2026-test', label: 'Test: 2026 teams, made-up results through round 2', results: madeUpResults(2, 64) };
