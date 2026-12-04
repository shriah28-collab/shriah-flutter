// Public values only. Never put a service role key here.
// Build with --dart-define=SB_ENV=live to point at the live database (only after the owner approves).
const _env = String.fromEnvironment('SB_ENV', defaultValue: 'test');

const _testUrl = 'https://fauqsskztslvkvheubzh.supabase.co';
const _testKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZhdXFzc2t6dHNsdmt2aGV1YnpoIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYzMTg5MzksImV4cCI6MjExMTg5NDkzOX0.LCpjydo1bUpCYmcIIDx_T9-L6NrlHhWCBDF59zw8Qng';

const _liveUrl = 'https://zxhdnvvwzaxjeopcpxqx.supabase.co';
const _liveKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Inp4aGRudnZ3emF4amVvcGNweHF4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUzMTczNjAsImV4cCI6MjExMDg5MzM2MH0.wmsbi_cWZx0_t80FOfztneLDBtIp8MOTtNaLo0SWCRk';

const isLiveDb = _env == 'live';
const supabaseUrl = isLiveDb ? _liveUrl : _testUrl;
const supabaseAnonKey = isLiveDb ? _liveKey : _testKey;
