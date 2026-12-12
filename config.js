// Supabase connection for the LIBS Referral Map.
// The anon / publishable key is meant to be public: it only lets the page call the
// passcode-protected functions in setup.sql, never read the tables directly.
window.RM_CONFIG = {
  url: "https://thgegispahfavdibjdta.supabase.co",
  key: ""   // anon public key (eyJ...) or publishable key (sb_publishable_...)
};
