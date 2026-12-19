# PACT Web preview

[PACT Web](https://pact-web-preview.suvra-stg.workers.dev) is deployed on Cloudflare Workers with Durable Objects. Its Web code is unchanged in v16.0.1. The browser displays a short-lived QR/code request; the owner app is designed to compare a safety code and select an access level and folder scope. The source includes view-only, review and direct-edit paths, refresh, reconnect and disconnect logic.

Live HTTPS reachability passed for the page, JavaScript, Android association file and health endpoint in v15.5; fifteen Web tests passed then. **No physical v16.0.1 browser pairing or access-tier acceptance is recorded.** A live page alone does not establish secure approval or successful note transfer. Use fake data until those checks pass.

The loopback Node server remains a development aid. Deployment requires the exact pinned HTTPS origin and owner-controlled Cloudflare account. Test 50 concurrent sessions and hosting limits before making capacity or cost claims. See [status](STATUS.md), [test plan](TESTING.md) and the [Web source](../web/README.md).
