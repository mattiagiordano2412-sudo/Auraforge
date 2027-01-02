B80 corrects the actual provider discrepancy observed in two live TikTok tests:
Apify echoes the short link in url and returns its real string videoId separately.
The app independently checks the official oEmbed ID and exact link (or full URL ID).
The Actor build tagged latest couldn't be loaded; 0.1.6 started successfully.
The batch timed out after 300 seconds, two of three actual rows returned speech
and visual summaries with matching TikTok IDs. Single-video run is asynchronous,
600s server timeout, $0.020 per run cap; polls its own run and fetches JSON fields.
No full media/audio downloads. Still a personal free plan. 
