---
name: Currency conversion error
about: If you have problems with currency conversion use this template
title: ''
labels: ''
assignees: ''

---

**Before you create an issue make sure to follow these steps so you can provide concise information**

This workflow needs no API keys. Fiat rates come from Frankfurter, with the fawazahmed0 currency API as a fallback.

1.- **Did you refresh the rates?**
Open Alfred and run the rates refresh keyword, or delete the cached rates in the workflow data folder, then try again.

2.- **Can your Mac reach the service?**
Open the Terminal.app and run:

```
curl "https://api.frankfurter.app/latest?from=USD"
```

If it prints a JSON object with a `rates` list the service works. If not, the cause is your network, proxy or VPN and not the workflow; fix that and try again before creating an issue.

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
 - OS: [e.g. Mac OS 10.15.15]
 - Alfred Version [e.g. 4]

**Additional context**
Add any other context about the problem here.
