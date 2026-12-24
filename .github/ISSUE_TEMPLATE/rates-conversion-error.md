---
name: Rates conversion error
about: If you have problems with currency or crypto conversion use this template
title: ''
labels: ''
assignees: ''

---

**Before you create an issue make sure to follow these steps so you can provide concise information**

This workflow needs no API keys. Currency rates come from Frankfurter, with the fawazahmed0 currency API as a fallback. Crypto prices come from CoinGecko, with Coinbase as a fallback.

1.- **Did you refresh the rates?**
Open Alfred and run the rates refresh keyword, or delete the cached rates in the workflow data folder, then try again.

2.- **Can your Mac reach the service?**
Open the Terminal.app and run the command for the rates that fail.

Currency:

```
curl "https://api.frankfurter.dev/v1/latest?base=USD"
```

Crypto:

```
curl "https://api.coingecko.com/api/v3/simple/price?ids=bitcoin&vs_currencies=usd"
```

A JSON object with a rate or price means that service works. Any other reply can come from the service itself (outage, rate limit, redirect) as well as from your network, proxy or VPN. The workflow has fallback sources and cached rates, so include the output in your issue.

**Describe the bug**
A clear and concise description of what the bug is.

**To Reproduce**
Steps to reproduce the behavior:
1. Open Alfred '...'
1. Type '...'
2. See error

**Expected behavior**
A clear and concise description of what you expected to happen.

**Debug Output**
![Debug](https://user-images.githubusercontent.com/1219228/82741985-23988800-9d1e-11ea-84d0-151b9bd1db09.png "Debug")

Please enable debug (see image) open Alfred and type the conversion that it's not working, you will see that the debug window is populated with a lot of text, please paste that text in here.

**System information:**
 - OS: [e.g. macOS 14.5; 12 or later]
 - Alfred Version [e.g. 5.5]

**Additional context**
Add any other context about the problem here.
