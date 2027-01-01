B79 candidate: official Apify API integration for public TikTok links.
No account token is embedded. The one-time token setup lives in secure iOS Keychain.
Before a run, the app verifies FREE tier, $0 monthly base price, not paying,
available credit and $5 ceiling, then caps a single run to $0.020, 1 video,
180 seconds. Provider's documented $5/month free plan renews; actual cost and
coverage depend on output and provider availability. No direct media/audio fetch.
The provider returns a transcript, timed visual descriptions, and screen text.
Reject incomplete scene results and mismatched video ID, never pretend a caption
is the video. Short links use TikTok official public oEmbed ID. 
Test fixtures are synthetic and reflect documented response shape, not live calls.
A real Apify account, free plan and API token are needed for actual acceptance.
Reference: https://apify.com/tactful_anvil/tiktok-video-analyzer-ai
https://apify.com/pricing
https://docs.apify.com/api/v2/actor-run-sync-get-dataset-items-post
https://docs.apify.com/api/v2/users-me-get
https://docs.apify.com/api/v2/users-me-limits-get
