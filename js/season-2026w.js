// The women's 2026 field and every result, for practice pools.
// Regions are ordered so that the first two met in one national semifinal and the last two in the other.
import { resultsFromScores, REGION_LETTERS } from './engine.js';
import { details2026w } from './details-2026.js';
const R = {
  'Fort Worth 1': ['UConn','Vanderbilt','Ohio St.','North Carolina','Maryland','Notre Dame','Illinois','Iowa St.','Syracuse','Colorado','Fairfield','Murray St.','Western Illinois','Howard','High Point','UTSA'],
  'Sacramento 4': ['South Carolina','Iowa','TCU','Oklahoma','Michigan St.','Washington','Georgia','Clemson','USC','Virginia','South Dakota St.','Colorado St.','Idaho','UC San Diego','Fairleigh Dickinson','Southern'],
  'Sacramento 2': ['UCLA','LSU','Duke','Minnesota','Ole Miss','Baylor','Texas Tech','Oklahoma St.','Princeton','Villanova','Nebraska','Gonzaga','Green Bay','Charleston','Jacksonville','Cal Baptist'],
  'Fort Worth 3': ['Texas','Michigan','Louisville','West Virginia','Kentucky','Alabama','NC State','Oregon','Virginia Tech','Tennessee','Rhode Island','James Madison','Miami (OH)','Vermont','Holy Cross','Missouri St.']
};
const WAS = { B10: 'Virginia/Arizona St.', B16: 'Southern/Samford', C11: 'Nebraska/Richmond', D16: 'Missouri St./Stephen F. Austin' };
const field = {};
Object.values(R).forEach((t, i) => t.forEach((n, s) => { const k = REGION_LETTERS[i] + (s + 1); field[k] = { n, ...details2026w[n] }; if (WAS[k]) field[k].was = WAS[k]; }));
const G = `UConn 90 UTSA 52|Syracuse 72 Iowa St. 63|Maryland 99 Murray St. 67|North Carolina 82 Western Illinois 51|Notre Dame 79 Fairfield 60|Ohio St. 75 Howard 54|Illinois 66 Colorado 57|Vanderbilt 102 High Point 61
UConn 98 Syracuse 45|North Carolina 74 Maryland 66|Notre Dame 83 Ohio St. 73|Vanderbilt 75 Illinois 57|UConn 63 North Carolina 42|Notre Dame 67 Vanderbilt 64|UConn 70 Notre Dame 52
UCLA 96 Cal Baptist 43|Oklahoma St. 82 Princeton 68|Ole Miss 81 Gonzaga 66|Minnesota 75 Green Bay 58|Baylor 67 Nebraska 62|Duke 81 Charleston 64|Texas Tech 57 Villanova 52|LSU 116 Jacksonville 58
UCLA 87 Oklahoma St. 68|Minnesota 65 Ole Miss 63|Duke 69 Baylor 46|LSU 101 Texas Tech 47|UCLA 80 Minnesota 56|Duke 87 LSU 85|UCLA 70 Duke 58
Texas 87 Missouri St. 45|Oregon 70 Virginia Tech 60|Kentucky 71 James Madison 56|West Virginia 82 Miami (OH) 54|Alabama 68 Rhode Island 55|Louisville 72 Vermont 52|NC State 76 Tennessee 61|Michigan 83 Holy Cross 48
Texas 100 Oregon 58|Kentucky 74 West Virginia 73|Louisville 69 Alabama 68|Michigan 92 NC State 63|Michigan 71 Louisville 52|Texas 76 Kentucky 54|Texas 77 Michigan 41
South Carolina 103 Southern 34|USC 71 Clemson 67|Michigan St. 65 Colorado St. 62|Oklahoma 89 Idaho 59|Washington 72 South Dakota St. 54|TCU 86 UC San Diego 40|Virginia 82 Georgia 73|Iowa 58 Fairleigh Dickinson 48
South Carolina 101 USC 59|Oklahoma 77 Michigan St. 71|TCU 62 Washington 59|Virginia 83 Iowa 75|South Carolina 94 Oklahoma 68|TCU 79 Virginia 69|South Carolina 78 TCU 52
South Carolina 62 UConn 48|UCLA 51 Texas 44|UCLA 79 South Carolina 51`
  .split(/[|\n]/).map(g => { const m = g.match(/^(.+) (\d+) (.+) (\d+)$/); return [m[1], +m[2], m[3], +m[4]]; });
export const season2026w = { id: '2026w', label: 'Practice: 2026 women’s teams, real results', year: 2026, practice: true, regions: Object.keys(R), field, results: resultsFromScores(field, G).results, locksAt: '2026-03-20T15:00:00Z' };
export const season2027w = { id: '2027w', label: 'Women’s 2027 tournament', year: 2027, practice: false, regions: ['Region 1', 'Region 2', 'Region 3', 'Region 4'], field: null, results: {}, locksAt: '2027-03-19T15:00:00Z' };
