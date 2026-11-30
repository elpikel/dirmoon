# Getting the Google credentials

dirmoon uses one Google service, and it is optional:

| Line in `.env` | What it turns on | Without it |
|---|---|---|
| `PAGESPEED_API_KEY` | The phone speed check in the Site Scan | The report says speed was not checked |

It takes five minutes and every Existing Site research uses it.

It is set up in the [Google Cloud console](https://console.cloud.google.com/). Menu names below come from Google's documentation as read on 26 November 2026; Google renames these pages from time to time, so a label may differ slightly.

## Before you start: a project

Everything in Google Cloud lives in a project.

1. Open <https://console.cloud.google.com/> and sign in with the Google account that should own dirmoon's credentials.
2. Click the project picker at the top of the page, then **New project**.
3. Name it (for example `dirmoon-dev`) and click **Create**.
4. Make sure that project is selected in the picker for every step below.

The PageSpeed Insights API has no price list, and creating a project does not ask for a billing account. Google's pages don't state outright that no billing account is ever needed, so if the console asks for one, that is Google's requirement, not dirmoon's.

## PageSpeed key (`PAGESPEED_API_KEY`)

1. In the console's search bar, type **PageSpeed Insights API** and open it from the results (it is in **APIs & Services > Library**).
2. Click **Enable**.
3. Go to **APIs & Services > Credentials**.
4. Click **Create credentials > API key**.
5. In the form, restrict the key to one API: under API restrictions choose **Restrict key** and tick **PageSpeed Insights API**. A key that leaks can then be used for nothing else.
6. Leave the application restriction (IP addresses) off for local use: Google does not support localhost or internal addresses there. On a production server with a fixed outbound IP address, add that address.
7. Create the key and copy it.

Add it to `.env`:

```
export PAGESPEED_API_KEY=paste-the-key-here
```

Restart the server with `source .env && mix phx.server`. The next Site Scan checks phone speed.

**Quota.** Google's documentation gives no figure. Other sources mention about 25,000 requests a day; the real value for your project is on the API's **Quotas** page in the console. dirmoon normally makes one request per Site Scan; a check that failed is tried again when the scan is retried.

**If it doesn't work.** The report's phone section says why speed was not checked:

| What you see or what Google answers | Meaning | What to do |
|---|---|---|
| "Google's speed test isn't connected here" | No key reached the server, the key is wrong or deleted, or the API isn't enabled in the key's project. dirmoon shows the same line for all three | Check the `export` line, copy the key again from **Credentials**, check the API is enabled in the same project as the key, and that the key's restriction includes PageSpeed Insights API |
| "busy" in the report | The quota is used up | Wait, or check the Quotas page |
| "couldn't open your home page" | Google's test could not load the site | The site is down, slow, or blocks Google's test |

## What ends up in `.env`

```
# Google PageSpeed Insights: phone speed in the Site Scan
export PAGESPEED_API_KEY=...
```

Keep `.env` out of git (it already is) and never paste this value into a chat, an issue or a screenshot. If it leaks, delete it in the console and create a new one.
