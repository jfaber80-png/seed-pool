// Site settings. Leave supabaseUrl empty to run in preview mode (everything saved in this browser only).
export const config = {
  supabaseUrl: 'https://munbktjvmgncixtavgaa.supabase.co',
  supabaseAnonKey: 'sb_publishable_ZCPmBcokTXBZhpTEa6dj2w_eLhbU7ux', // public by design. Never put a secret key here.
  siteName: 'Seed Pool',
  operatorName: '',           // legal name of whoever runs the site, shown in the terms and privacy notice
  contactEmail: '',           // where privacy and support requests go
  governingState: '',         // e.g. Texas
  allowFeeTracking: true,     // false hides every entry-amount and prize feature site-wide
  fullPoolPrices: [[40, 15], [80, 39], [1000, 79]],   // software price per pool, per season: [up to this many entries, dollars]
  freePoolEntries: 25         // shown in the app; the database enforces its own copy (plan_limit)
};
