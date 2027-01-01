# Changelog

What each release changed for you, newest first. Each line is a commit's summary, linked to its full description and diff. Releases before 2.3.2 are described by their release commits.

## 3.9.3 - 2027-01-01

### Fixes

- Keep visitors out of client logs and Rails JSON ([`dfd0269`](https://github.com/internetdata/sdk-ruby/commit/dfd026991c1b22d23285350fd48b3db99e15cb8e))
- Reject an empty block condition list when building middleware ([`c63a5bf`](https://github.com/internetdata/sdk-ruby/commit/c63a5bf9f54b838fd4b45fa8f55abbc7c5d6bb70))
- Keep the API key and base URL login out of client JSON in Rails ([`45e261c`](https://github.com/internetdata/sdk-ruby/commit/45e261c377a594f4030549ab0b9a86cae0d79f16))
- Ignore false and empty alternatives in middleware block conditions ([`e18fbc9`](https://github.com/internetdata/sdk-ruby/commit/e18fbc93ccd11c71fe8ab2e304688a059d82ed6e))
- Recognize more crawlers when allow_bots is on ([`1826a4b`](https://github.com/internetdata/sdk-ruby/commit/1826a4b629df057d40084dbf207c3671ed8ac29e))

## 3.9.2 - 2026-12-30

### Fixes

- Refuse a base URL whose port is 0 or past 65535 ([`f638811`](https://github.com/internetdata/sdk-ruby/commit/f638811459d916af28e6f61e0644ca350cec66ea))
- Middleware: leave bracketed text holding a space or line break as it stands ([`3096958`](https://github.com/internetdata/sdk-ruby/commit/30969583f22c58c9e76bb8136f0a9e32bf367a8e))
- Middleware: read an address a selector answers as UTF-16 or UTF-32 ([`5d72ac1`](https://github.com/internetdata/sdk-ruby/commit/5d72ac18792ee9811a2ec6d0263fc315b5ebef67))
- Send an ISO-8859-1 or binary User-Agent as UTF-8, as a batch does ([`35421d6`](https://github.com/internetdata/sdk-ruby/commit/35421d6adbd28d921be50d3c37737d7cfebaf84b))
- Looking up a private address no longer freezes the string you passed ([`0a955ab`](https://github.com/internetdata/sdk-ruby/commit/0a955ab92a8792bed38ca1d2ce33b8844b2edb7f))
- Take the published spec of 2026-12-29: new words for a low ISP proxy confidence ([`5ac1887`](https://github.com/internetdata/sdk-ruby/commit/5ac188795fecf98920f4cc0d79923b22c19e23a0))
- Middleware: recognize more crawlers ([`1a058f6`](https://github.com/internetdata/sdk-ruby/commit/1a058f62fc638614753b0bacf23a46181b88c0c3))

## 3.9.1 - 2026-12-29

### Fixes

- Refuse every unencoded @ after a base URL's host ([`f0ec184`](https://github.com/internetdata/sdk-ruby/commit/f0ec184bdc4f4c2cba8c7811aa34e610c5e2523f))
- Send a base URL's login as Basic auth when there is no API key ([`4d904b2`](https://github.com/internetdata/sdk-ruby/commit/4d904b230a249497dc24b301593f3fb589ac4842))
- Refuse a base URL whose password ends the host early ([`b73e11b`](https://github.com/internetdata/sdk-ruby/commit/b73e11bcc97f7e3842983c4e51c93a5baa47832b))
- Refuse an api_key or base_url in an unusable encoding with an ArgumentError ([`5e68e90`](https://github.com/internetdata/sdk-ruby/commit/5e68e907bdb0fa46246967925c50c2b6d680bdf9))
- Middleware: read an address a proxy wrote with its port ([`ef67f76`](https://github.com/internetdata/sdk-ruby/commit/ef67f766761daf90800ba9b8d1ff23de9b05295a))
- Keep tokens, API keys and device codes out of a printed OAuth answer ([`294033a`](https://github.com/internetdata/sdk-ruby/commit/294033aef44725c02af9e0d7e7778bb63f94efd7))
- Middleware: recognize three more crawlers ([`7068b62`](https://github.com/internetdata/sdk-ruby/commit/7068b621873026862fdb402c9391a3b18bbe50a2))

## 3.9.0 - 2026-12-28

### Features

- Spec 2026.12.27.2: resproxy and mobproxy say how the address matched ([`03a8eac`](https://github.com/internetdata/sdk-ruby/commit/03a8eacba2b2888d8360981e9d0e9ae892e2f2f8))

### Fixes

- Middleware: recognize five more crawlers ([`876c4f5`](https://github.com/internetdata/sdk-ruby/commit/876c4f54026cca670fe6206e9cb60bd6a6c7358d))
- Keep over-long batch lines from failing the addresses sent with them ([`7a2a048`](https://github.com/internetdata/sdk-ruby/commit/7a2a048e824d01b436f45ef97dd17cc4911ac30c))
- Take a UTF-16 dataset ID or build instead of raising an encoding error ([`7bf4aed`](https://github.com/internetdata/sdk-ruby/commit/7bf4aedea0bb27d9b7828d1dbe26e392f5bcd977))
- Refuse a download redirect that is no whole http(s) URL ([`d2b04ab`](https://github.com/internetdata/sdk-ruby/commit/d2b04ab9ca8d0d71ea0edbb31004ccc24fd79026))

## 3.8.1 - 2026-12-27

### Fixes

- Middleware: read four more crawlers' names ([`3171c1a`](https://github.com/internetdata/sdk-ruby/commit/3171c1a287b213c9fdf7aa3417fb4c3753930858))
- Refuse an answer that leaves out expires or another member that may be null ([`c6c5460`](https://github.com/internetdata/sdk-ruby/commit/c6c5460b90641a2be5ac75e9d24b366612f710b8))
- Raise network, not server_error, for a download redirect that leads nowhere ([`b6f9c96`](https://github.com/internetdata/sdk-ruby/commit/b6f9c96df801ba8c4d0cd14079c260d850c8babf))
- Take UTF-16 and other wide text without raising an encoding error ([`f36b936`](https://github.com/internetdata/sdk-ruby/commit/f36b936f8feae69458f3a3424749a2c2d712d84e))
- Middleware: read a header holding a bad byte instead of raising ([`1730415`](https://github.com/internetdata/sdk-ruby/commit/1730415d258f38803180ac1bc3db4e591cdfb3d7))
- Middleware: log nothing for a 404 to a zoned address ([`b460480`](https://github.com/internetdata/sdk-ruby/commit/b4604806beacd994527bb0f6308252af643d6193))

## 3.8.0 - 2026-12-26

### Features

- Middleware: say when a crawler's agent was withheld from the lookup ([`da98077`](https://github.com/internetdata/sdk-ruby/commit/da98077cd51bac89349a103d19bcfa48d1b158c0))
- Spec 2026.12.25: a place carries region and coord_precision ([`236f119`](https://github.com/internetdata/sdk-ruby/commit/236f1196ffdf54dedfaa7e4abffb06a94e8aa5a3))
- Middleware: log an error when a lookup answers 404, a wrong base URL ([`dc1c40d`](https://github.com/internetdata/sdk-ruby/commit/dc1c40d0c6b02ff480cffccb3dcd047ada2ff3d8))

### Fixes

- Refuse a lookup answer holding a null, such as is_vpn or vpn ([`851b2cc`](https://github.com/internetdata/sdk-ruby/commit/851b2cc5552fd56dcddd8858c13a77da90500317))
- Leave the text given out of the not-an-address error ([`def7add`](https://github.com/internetdata/sdk-ruby/commit/def7addd81d733cc4060958b4b4051f61f67b251))
- Refuse a bracketed address or a UTF-16 one in lookup, with nothing sent ([`97fb677`](https://github.com/internetdata/sdk-ruby/commit/97fb677a68afe93c08c32875fe142338af8a4971))
- Read a `::` before five groups and a dotted tail as the address it is ([`750b8ca`](https://github.com/internetdata/sdk-ruby/commit/750b8cae146071a56760d27dd58a2b2ca93b5bee))
- Keep a signed download link out of a database error's cause ([`9687d08`](https://github.com/internetdata/sdk-ruby/commit/9687d0846b0e048e6e616e3ce1e88b280a403a0b))
- Leave a base URL holding a login out of the error that refuses it ([`1631afd`](https://github.com/internetdata/sdk-ruby/commit/1631afdd6268425a2fe777b0b18ecf9059a56f65))
- Batch: convert a User-Agent held in another encoding rather than relabel it ([`f7b28f8`](https://github.com/internetdata/sdk-ruby/commit/f7b28f86aaddbbcb114edc02d7f5f0358aa5c8c7))
- Middleware: warn of a missing member inside a list of alternatives ([`b348d0e`](https://github.com/internetdata/sdk-ruby/commit/b348d0e988021c5a9725e2b72782c693420496c4))
- Middleware: recognize 8 more crawlers ([`dbdf9cb`](https://github.com/internetdata/sdk-ruby/commit/dbdf9cb44da7c127fb0a4c746c97946f45fdad48))
- Middleware: recognize seven more crawlers ([`c723cf3`](https://github.com/internetdata/sdk-ruby/commit/c723cf3493733c52008240d51258b24ca2ffaedb))

## 3.7.0 - 2026-12-24

### Features

- Middleware: log a refused key and a failed lookup, and warn of a missing key ([`5e7ffb5`](https://github.com/internetdata/sdk-ruby/commit/5e7ffb52091d91bf0d07243d19185169cf0d4aa4))
- Middleware: match a Symbol or a Range in a block condition, refuse the rest ([`0814ece`](https://github.com/internetdata/sdk-ruby/commit/0814eceaf3bdc7c58a158e8512b13aa2eb9078a4))
- Middleware: report a misspelled bound operator by its path ([`e9564b8`](https://github.com/internetdata/sdk-ruby/commit/e9564b829f9bd7033ca6b51443f747ae4aad8179))
- Middleware: say why a process forked after a request checks nobody ([`8af3532`](https://github.com/internetdata/sdk-ruby/commit/8af35324a543093fece00e3669945316b137742e))

### Fixes

- Middleware: cut a long User-Agent to the 1,024 bytes the API reads ([`a0f1d14`](https://github.com/internetdata/sdk-ruby/commit/a0f1d14d5928abefb4d082621e8ea460f4975649))
- Middleware: allow_bots sends the User-Agent of 8 more named crawlers ([`8482770`](https://github.com/internetdata/sdk-ruby/commit/8482770473928ffd6a7b448fefbd8101748fd6a5))
- Raise InternetData::Error, not retried, in a process forked after a request ([`72e97e9`](https://github.com/internetdata/sdk-ruby/commit/72e97e99b12fdc639672796f2d365a324b60b5aa))
- Refuse an option no call can run on, and read nil as the default ([`dd20dc7`](https://github.com/internetdata/sdk-ruby/commit/dd20dc72c87bd8b159c582b832c8e03faba13c9a))
- Middleware: refuse an on_warn or on_error that cannot be called, and read false as unset ([`134f36b`](https://github.com/internetdata/sdk-ruby/commit/134f36bc7fe851c60e18a6c50aa2bf9c0bc1ef74))
- Wait out a batch's Retry-After with no request still in flight ([`573ce22`](https://github.com/internetdata/sdk-ruby/commit/573ce22e9926ebe16ba20d87aaec4a1850192c6b))
- Answer an address or a User-Agent that is no UTF-8 without a raw error ([`058ef4b`](https://github.com/internetdata/sdk-ruby/commit/058ef4b321b29217174d42524964bf6766d8ca27))
- Retry a batch answer whose results or errors is not an object ([`3137d0b`](https://github.com/internetdata/sdk-ruby/commit/3137d0b8a9956687ec973ec8864616477e5c31bb))
- Look up an IPAddr as the address it holds ([`0875270`](https://github.com/internetdata/sdk-ruby/commit/0875270df500f731fb2a6227c123d127b6a015d0))
- Build a client where a bare ::Rails has no logger ([`25ad4f0`](https://github.com/internetdata/sdk-ruby/commit/25ad4f097b0feb26866874302fa590f67caef8bc))
- Retry a download redirect whose Location is empty ([`f557782`](https://github.com/internetdata/sdk-ruby/commit/f55778271d48c148689eb881ec215d7b5d6fc602))
- Leave the API key out of inspect ([`2e9a7a7`](https://github.com/internetdata/sdk-ruby/commit/2e9a7a75d4bc655121e009fa3cae117f7d75b3f4))

## 3.6.2 - 2026-12-23

### Fixes

- Middleware: keep crawler agents for public addresses alone ([`843f509`](https://github.com/internetdata/sdk-ruby/commit/843f509eb2461e433f25d04bbca7229ab77761ba))
- Middleware: the non-public address warning leaves the zone out ([`b893adb`](https://github.com/internetdata/sdk-ruby/commit/b893adbabb7d17593df1e0e924e73452e0409492))
- Middleware: warn of a non-public client address once, whatever the address ([`3c68df8`](https://github.com/internetdata/sdk-ruby/commit/3c68df8d07505a880b1e5b5bb081c0dc3f289ed2))
- Cache: one entry for every spelling of an IPv6 address ([`4133940`](https://github.com/internetdata/sdk-ruby/commit/4133940a58d4909f0a02736640ebe79091fc5aaa))
- Read a zoned address such as fe80::1%br-lan as the bogon it is ([`38591f8`](https://github.com/internetdata/sdk-ruby/commit/38591f8220452ca88bc383b34db7f42c7eea9966))
- Spec 2026.12.22.2: a spent quota, and is_tor as any Tor node ([`950e256`](https://github.com/internetdata/sdk-ruby/commit/950e256fe3e4644b23b9e643692363f5f50f404a))
- Middleware: allow_bots sends the User-Agent of 14 more named crawlers ([`b278863`](https://github.com/internetdata/sdk-ruby/commit/b278863fb5d5b5f9359e714eaacd8fd36ca1c7f7))
- Spec 2026.12.22: the 429 for a day's keyless lookups, and how sure a confidence is ([`5c5374e`](https://github.com/internetdata/sdk-ruby/commit/5c5374e4e224ad226d6ba0616502cd5a31ef7038))
- Middleware: allow_bots sends the User-Agent of Klaviyo's crawler ([`db3dbaa`](https://github.com/internetdata/sdk-ruby/commit/db3dbaa76482108506c371e45f6a83f6788bde22))

## 3.6.1 - 2026-12-21

### Fixes

- Middleware: a NaN bound is refused when built ([`d2c3899`](https://github.com/internetdata/sdk-ruby/commit/d2c38993933e7ff14c633db486edde77e3edaa66))
- Middleware: allow_bots sends the User-Agent of 6 more named crawlers ([`699cb25`](https://github.com/internetdata/sdk-ruby/commit/699cb2537ca46806e8a98cd27bd1b0a75f7521e0))
- Middleware: allow_bots sends the User-Agent of 6 more named crawlers ([`28d3356`](https://github.com/internetdata/sdk-ruby/commit/28d3356314671eaec45a1ac255bf4fed7768628f))
- Re-pin the spec to 2026.12.19: other_origins items are int64 ([`070d972`](https://github.com/internetdata/sdk-ruby/commit/070d972040b6b57ff67af28ad60681451a4f7021))
- Middleware: allow_bots sends the User-Agent of 7 more named crawlers ([`513b339`](https://github.com/internetdata/sdk-ruby/commit/513b339c11e9f0f13caf975623c0c65f3f3e8f57))
- Middleware: allow_bots sends the User-Agent of 2 more named crawlers ([`092a045`](https://github.com/internetdata/sdk-ruby/commit/092a0455c8bd72177f2faf2b09e5e90e9242a7df))
- Middleware: allow_bots sends the User-Agent of 4 more named crawlers ([`575d65b`](https://github.com/internetdata/sdk-ruby/commit/575d65baad26d8fbf768b42510038a8694068b52))

## 3.6.0 - 2026-12-16

### Features

- Read where an address is: is_place and place (IP Place) ([`575d408`](https://github.com/internetdata/sdk-ruby/commit/575d408d1a8387b6f5be6a0161558cf9b7ca5fbf))
- Spec 2026.12.16: IP Place's is_place and place ([`d9b990b`](https://github.com/internetdata/sdk-ruby/commit/d9b990be8465767ed39d164a489c1091e5e45a99))

### Fixes

- A capped answer's error says the organization's quota is used up ([`10e7fec`](https://github.com/internetdata/sdk-ruby/commit/10e7fec9d611945d01b7b293ee1368ab48a2c1d0))
- Middleware: allow_bots sends the User-Agent of 9 more named crawlers ([`fffe923`](https://github.com/internetdata/sdk-ruby/commit/fffe9238ae7498afed097f8740192e10ded54245))

## 3.5.1 - 2026-12-15

### Fixes

- An empty error message falls back to the API's rc ([`1065c15`](https://github.com/internetdata/sdk-ruby/commit/1065c1552379515778c38277ff474ab837aefc88))
- README: a paid plan, at the volume you need, with no plan named ([`cf6f473`](https://github.com/internetdata/sdk-ruby/commit/cf6f473a9e3749ca7af42643f465204c45665be7))
- Spec 2026.12.14.2: what a paid plan answers, with no plan named ([`6e175db`](https://github.com/internetdata/sdk-ruby/commit/6e175db4f4158483a0edf3e466234d149ec0afce))
- Middleware: allow_bots sends the User-Agent of 2 more named crawlers ([`8fa713a`](https://github.com/internetdata/sdk-ruby/commit/8fa713a1c859c65425abeabbba979a10380fc321))
- Spec 2026.12.14: an ISP proxy's medium confidence, reworded ([`f0939bf`](https://github.com/internetdata/sdk-ruby/commit/f0939bfbc7b5c077997712b1709c5ed8a268180f))
- Middleware: allow_bots sends the User-Agent of 5 more named crawlers ([`c3d6460`](https://github.com/internetdata/sdk-ruby/commit/c3d64608dd9b7b2024de56c0e14901afb4f324cb))
- README: plainer wording ([`88d4efb`](https://github.com/internetdata/sdk-ruby/commit/88d4efb4a28d9f54c73335e93073739fa1c00fe6))
- Spec 2026.12.12.2: two response examples follow what the API answers ([`fb8e787`](https://github.com/internetdata/sdk-ruby/commit/fb8e7878718f6b4171d9940ebca02ca451d84be9))
- Middleware: allow_bots sends the User-Agent of 4 more named crawlers ([`0fab97e`](https://github.com/internetdata/sdk-ruby/commit/0fab97e87442b7544c4d2fb178bbb75613e9ddb3))
- Middleware: allow_bots sends the User-Agent of 7 more named crawlers ([`1e247e6`](https://github.com/internetdata/sdk-ruby/commit/1e247e6a6ef26d0308305ce3aea06bbc369beb86))

## 3.5.0 - 2026-12-11

### Features

- Read the domains an organization's IP ranges are listed under: ip_ranges.domains and a range's domain ([`822af25`](https://github.com/internetdata/sdk-ruby/commit/822af251c17d8ed9caef9b9cd1adff47f8466702))
- Nine more crawler terms, and drop an OAuth host test vector that names no valid host ([`cc55449`](https://github.com/internetdata/sdk-ruby/commit/cc55449bf278948a8f61deee94603a78607674fc))

## 3.4.0 - 2026-12-10

### Fixes

- Middleware: warn of an option it does not read, naming the nearest one ([`548197a`](https://github.com/internetdata/sdk-ruby/commit/548197a5901a2a0050dec5d6986967f1704f3598))
- Five more crawler terms, and five more OAuth host test vectors ([`9886cbb`](https://github.com/internetdata/sdk-ruby/commit/9886cbbc7308d925aeb90663211c322115dd411b))
- Middleware: allowBots sends the User-Agent of 5 more named crawlers ([`dff8104`](https://github.com/internetdata/sdk-ruby/commit/dff8104c63fb6f15aa433d06d0abcd6a42502d01))

## 3.3.1 - 2026-12-08

### Fixes

- Middleware: allow_bots sends the User-Agent of 36 more named crawlers ([`5fd172b`](https://github.com/internetdata/sdk-ruby/commit/5fd172b8433b4a2f735cd3b0ba02ea8d49e10b18))

## 3.3.0 - 2026-12-07

### Fixes

- Middleware: log a spent quota (429 quota_exceeded) once a minute ([`4dfceec`](https://github.com/internetdata/sdk-ruby/commit/4dfceec442c6965ef44256e20e052685ad2aa564))
- Spec 2026.12.06: is_pubproxy names its 90-day window; list and downloads document a 503 ([`4ea6292`](https://github.com/internetdata/sdk-ruby/commit/4ea62920dd1e191edf888f94946a2bcf276241a1))

## 3.2.0 - 2026-12-05

### Features

- Read whether an address is an ISP proxy: is_ispproxy and ispproxy ([`6c433e7`](https://github.com/internetdata/sdk-ruby/commit/6c433e7811e144196716cb3145c69c1ae3bf8be4))

### Fixes

- Docs: a free key answers the basics on its quota, and examples pass a key ([`782db9b`](https://github.com/internetdata/sdk-ruby/commit/782db9b94497ba27f7eceaa845218d886ef61015))

## 3.1.0 - 2026-12-03

### Features

- Add reverse_ip, reverse_asn, reverse_ns, reverse_mx and a domain's company; deprecate hosted_domains and cohosted_domains ([`55a1a46`](https://github.com/internetdata/sdk-ruby/commit/55a1a4656ca0c7a0e69026f50a7ed9adbf8403c2))

## 3.0.0 - 2026-11-29

### Breaking changes

- Raise quota_exceeded for an answer past the organization's allowance, and drop trial_expired ([`0a75d03`](https://github.com/internetdata/sdk-ruby/commit/0a75d032bfc4c1ea04114199c3a49a9f1b73c0a0))

### Features

- Middleware: a capped lookup fails open with nothing attached and logs an error ([`ae2f342`](https://github.com/internetdata/sdk-ruby/commit/ae2f3420049d684fa3cfdfa986d885b9d5c0849b))

### Fixes

- Spec 2026.11.29: every key's answer carries cap_reached, and trial_expired goes ([`2fd13c2`](https://github.com/internetdata/sdk-ruby/commit/2fd13c25542817c775d339f9b8bd3f624700ad06))

## 2.21.0 - 2026-11-29

### Fixes

- Hand back a lookup answer without company or abuse instead of failing the call ([`e7de982`](https://github.com/internetdata/sdk-ruby/commit/e7de982ff3fa18b6f32d88bd45b1c015b8c7d205))
- README: what a lookup without a key answers ([`7df85f2`](https://github.com/internetdata/sdk-ruby/commit/7df85f22056f6bebd441168ac0d9f344e31fd1d6))

## 2.20.1 - 2026-11-28

### Fixes

- Refuse a timeout past 2147483 seconds where it is set, never on the first call ([`777a5a5`](https://github.com/internetdata/sdk-ruby/commit/777a5a5bbe2938fca40f53930d26187dd9735d0b))

## 2.20.0 - 2026-11-28

### Features

- Hand back a vocabulary value as served ([`f6da76e`](https://github.com/internetdata/sdk-ruby/commit/f6da76ed6092f2415f0885568df92303938d5be3))
- Middleware: allow_bots sends only a crawler's User-Agent, at most four an address ([`8ab8ca4`](https://github.com/internetdata/sdk-ruby/commit/8ab8ca4f306ea5f08438de197a893af56d726abd))

### Fixes

- Middleware: a condition on the verdict is no plan gap for a request that sent no agent ([`9bf9b64`](https://github.com/internetdata/sdk-ruby/commit/9bf9b64d5fbef74cb57808d4a6d1b876ee656da3))
- Spec 2026.11.27: the free plan's trial is a window, never a UTC month ([`53fa151`](https://github.com/internetdata/sdk-ruby/commit/53fa151774781eca29f170746a30cedb9a1afb28))

## 2.19.0 - 2026-11-26

### Fixes

- Read a keyless answer without the bot, carrier, satellite and service flags ([`8197458`](https://github.com/internetdata/sdk-ruby/commit/819745851ad4a9809cc23b5d6c329ec1ec4a49a4))

## 2.18.0 - 2026-11-25

### Features

- Send the user agent of the request you are deciding on with a lookup ([`9430a15`](https://github.com/internetdata/sdk-ruby/commit/9430a15448955acb1d6b553b4a46b69bea1aa412))
- Middleware: allow_bots lets a crawler its operator vouches for through ([`66cc9e3`](https://github.com/internetdata/sdk-ruby/commit/66cc9e32d8115c0e0b2cddb57ccd931cccffa9da))

### Fixes

- Re-pin the spec to 2026.11.25: a paid field's description reads "On a paid plan" ([`97c89db`](https://github.com/internetdata/sdk-ruby/commit/97c89db52de409e253c871e5d4badae686109483))

## 2.17.0 - 2026-11-24

### Features

- Middleware: a condition on a list member matches when any element does ([`4959ee1`](https://github.com/internetdata/sdk-ruby/commit/4959ee1d6c96f43a9dccab350d922d2f28f4bf21))

### Fixes

- Re-pin the spec to 2026.11.23: every seen day is checked as a date ([`d873771`](https://github.com/internetdata/sdk-ruby/commit/d8737712ce2ab76aa5165695fa75b040139b652e))

## 2.16.1 - 2026-11-23

### Fixes

- Re-pin the spec to 2026.11.22: whose bot an unverified address names ([`afa4b8a`](https://github.com/internetdata/sdk-ruby/commit/afa4b8a3e40e65a15ed72e0dfe87e56aac5f268d))

## 2.16.0 - 2026-11-22

### Features

- Read whether a bot uses an address, and whose: is_bot and bot ([`8eb8092`](https://github.com/internetdata/sdk-ruby/commit/8eb809267797c800ceac410b26c253649981cdb5))

## 2.15.0 - 2026-11-20

### Features

- Read a paid domain answer's hosting, co-hosted domains, home page, redirects and backlinks ([`ae62593`](https://github.com/internetdata/sdk-ruby/commit/ae625934d2b3a37b032b2543629802c8a63837de))

## 2.14.3 - 2026-11-20

### Fixes

- Re-pin the spec to 2026.11.20: the free trial without a count or period ([`0892124`](https://github.com/internetdata/sdk-ruby/commit/08921245554db66bb1f9e862777241ab925e10bd))

## 2.14.2 - 2026-11-19

### Fixes

- README: the gem needs libcurl at runtime ([`95f0fad`](https://github.com/internetdata/sdk-ruby/commit/95f0fadb158af079f796ce9f80213409ee8c4be2))
- Cache a spent trial's or a reached cap's answer for a minute at most ([`682a9e9`](https://github.com/internetdata/sdk-ruby/commit/682a9e93bcdf59109e84a1337c8b9840d875fa88))

## 2.14.1 - 2026-11-18

### Fixes

- Re-pin the spec to 2026.11.17 as republished: KEY_OVER_HTTP on the account 403 ([`9fd19d9`](https://github.com/internetdata/sdk-ruby/commit/9fd19d9c14cead3754c0dcbbaa22c3284c06879f))

## 2.14.0 - 2026-11-17

### Features

- Read cap_reached on a paid answer past its overage cap ([`3edc986`](https://github.com/internetdata/sdk-ruby/commit/3edc986fc6e3f27c421336361570932d2de2aca5))

## 2.13.0 - 2026-11-16

### Features

- Read an AS's rank, neighbors and hosted domains, and the plan's name ([`81a3e58`](https://github.com/internetdata/sdk-ruby/commit/81a3e58c8e47148be336e509497296b8f46c0014))

## 2.12.0 - 2026-11-15

### Features

- Read hosted_domains' 10 most popular domains ([`5c389ce`](https://github.com/internetdata/sdk-ruby/commit/5c389cea0feb63065e45132472c8d878c040e15a))

## 2.11.1 - 2026-11-14

### Fixes

- Re-pin the spec to 2026.11.13 as republished: the ip.lookup scope 403 ([`c62080f`](https://github.com/internetdata/sdk-ruby/commit/c62080f5f2e4803cc0d00b11960ee5f525bbb6c9))

## 2.11.0 - 2026-11-14

### Features

- Add the framework middleware core ([`48c2631`](https://github.com/internetdata/sdk-ruby/commit/48c263187e1632a4dfef385f923650536c89218d))

### Fixes

- Resolve Rails at the top level, not inside our own namespace ([`b3a8b74`](https://github.com/internetdata/sdk-ruby/commit/b3a8b746aebe418242da33d08943761ea9dc6580))
- Word the non-IP refusal as the other InternetData SDKs do ([`ebe69ff`](https://github.com/internetdata/sdk-ruby/commit/ebe69ffdd3eef8c9569c00e51e0d5e7f87a9c537))

## 2.10.1 - 2026-11-13

### Fixes

- Re-pin the spec to 2026.11.13 again: a detail object requires no member ([`b56c567`](https://github.com/internetdata/sdk-ruby/commit/b56c567c5cde63716c625604e5c42c64e7d1c057))
- Refuse a lookup of anything but an IP address before sending it ([`c6045b9`](https://github.com/internetdata/sdk-ruby/commit/c6045b99ae7b3b67f46882f7be44237e009cdab6))
- Send every request to the client's base URL, whatever the spec's servers ([`2e7db4b`](https://github.com/internetdata/sdk-ruby/commit/2e7db4b2202e6e88142677ad898bd65b5b262b94))

## 2.10.0 - 2026-11-13

### Features

- Look up an address, an AS or a domain on api.internetdata.io ([`0dd201c`](https://github.com/internetdata/sdk-ruby/commit/0dd201cae62bb89fc460194ffa1db269e0e9af62))

### Fixes

- Re-pin the spec to 2026.11.13: the lookup and entitlement operations ([`41ddc2c`](https://github.com/internetdata/sdk-ruby/commit/41ddc2c671a5293102686fbbd6d078cb6f1f7e1f))

## 2.9.2 - 2026-11-13

### Fixes

- End a device poll at its deadline with no request past it ([`6b51fd3`](https://github.com/internetdata/sdk-ruby/commit/6b51fd3482beac6418ae3337424bd8455777a326))

## 2.9.1 - 2026-11-09

### Fixes

- Re-pin the spec to 2026.11.08: the token and revoke descriptions ([`13066cb`](https://github.com/internetdata/sdk-ruby/commit/13066cb21199bc3dc97e77dc1c8616f06d8495f9))

## 2.9.0 - 2026-11-07

### Features

- Download a named build: download_url, download and download_bytes take build: ([`cd80ae3`](https://github.com/internetdata/sdk-ruby/commit/cd80ae39599074a07332ce41c1237a895fe8a0d1))

## 2.8.8 - 2026-11-06

### Fixes

- Re-pin the spec to 2026.11.05: the download's build parameter ([`9c751d0`](https://github.com/internetdata/sdk-ruby/commit/9c751d0378128fa8702e7235c025f0af47a6f29d))

## 2.8.7 - 2026-11-03

### Fixes

- Re-pin the spec to 2026.11.02: ID and IDs in its descriptions ([`5a7c26c`](https://github.com/internetdata/sdk-ruby/commit/5a7c26cae06feef9c276363aeb681aa9ab384f24))
- Write ID and IDs in prose, never id or ids ([`bfceeb2`](https://github.com/internetdata/sdk-ruby/commit/bfceeb21a69cdc3e8e164f087ef4297ac69ad08b))

## 2.8.6 - 2026-10-31

### Fixes

- Read a database sample row only as an object ([`946ac9b`](https://github.com/internetdata/sdk-ruby/commit/946ac9b9d71c814c059e9964cb102ee96b01d121))
- Refuse a retries that is not an Integer from 0, where the client is built ([`1d08358`](https://github.com/internetdata/sdk-ruby/commit/1d08358ffb7d2e539fe03d2da98c11b90f69ed25))
- Refuse a key holding a control character, where the client is built ([`281c1cf`](https://github.com/internetdata/sdk-ruby/commit/281c1cfdf0af9230a0067a9f7052bb8880ca30cc))

## 2.8.5 - 2026-10-29

### Fixes

- Read a lowercase t or z in a date-time ([`d2c7fd5`](https://github.com/internetdata/sdk-ruby/commit/d2c7fd587cc82b6060340d1d879e1ad56cc0445b))

## 2.8.4 - 2026-10-21

### Fixes

- Re-pin the spec to 2026.10.21: a 403 for a refused address ([`0f3ade1`](https://github.com/internetdata/sdk-ruby/commit/0f3ade1e008e58bf65a466e17d2294dced18e013))

## 2.8.3 - 2026-10-20

### Fixes

- Read a database date only in its RFC 3339 form, on a real day ([`e251fa3`](https://github.com/internetdata/sdk-ruby/commit/e251fa30c67294117271dc9c36a325d3da4a6038))

## 2.8.2 - 2026-10-19

### Fixes

- Refuse a null the spec does not allow, at any depth ([`9a85aee`](https://github.com/internetdata/sdk-ruby/commit/9a85aee718922ba5c98b47a79d09e0e3d22f08b8))
- Read a Retry-After date only when it names a real day ([`fc2cfb5`](https://github.com/internetdata/sdk-ruby/commit/fc2cfb569b3c50a9fd41e1e6bb9c80b2ee919c58))

## 2.8.1 - 2026-10-18

### Fixes

- Re-pin the spec to 2026.10.18: client_id_issued_at is int64 ([`38a96b2`](https://github.com/internetdata/sdk-ruby/commit/38a96b23684b21485141fb7e4816d33b64f82978))

## 2.8.0 - 2026-10-18

### Features

- Add oauth.register, for RFC 7591 dynamic client registration ([`0dfa926`](https://github.com/internetdata/sdk-ruby/commit/0dfa926fd5692d7cd7536f6798323680aff3f6e8))

## 2.7.0 - 2026-10-17

### Features

- Re-pin the spec to 2026.10.16: dynamic client registration ([`622cfdd`](https://github.com/internetdata/sdk-ruby/commit/622cfdd00f80cce386bf85122c4dc372cc0d31e2))

## 2.6.4 - 2026-10-16

### Fixes

- Retry a database answer whose member has the wrong type ([`890dd72`](https://github.com/internetdata/sdk-ruby/commit/890dd726ec230b6b515d716ab28c62b101eef5a5))

## 2.6.3 - 2026-10-16

### Fixes

- Re-pin the spec to 2026.10.15: three descriptions in US spelling ([`1461baa`](https://github.com/internetdata/sdk-ruby/commit/1461baaf57dc4d7408a1ba3a3eb0496c3b553a7e))

## 2.6.2 - 2026-10-13

### Fixes

- Re-pin the spec to 2026.10.13: Open databases come with a license ([`38225fa`](https://github.com/internetdata/sdk-ruby/commit/38225fa7997ccbba9c76517b416725512f54e9f1))

## 2.6.1 - 2026-10-10

### Fixes

- Re-pin the spec to 2026.10.09: rotating a key needs apikeys.reveal ([`ed6b0df`](https://github.com/internetdata/sdk-ruby/commit/ed6b0df0c387921ecf2f8bd0d9f278c369aa5c2f))
- Send no Authorization header for a key of blanks alone ([`05b6fcd`](https://github.com/internetdata/sdk-ruby/commit/05b6fcdca0e8fdbb872746279dc257893c90cbc8))

## 2.6.0 - 2026-10-09

### Features

- Re-pin the spec to 2026.10.08, adding the Open databases' open flag ([`8a18e22`](https://github.com/internetdata/sdk-ruby/commit/8a18e22fe260fef355bb2ba8d8b52459eabc5d4e))

### Fixes

- Read a Retry-After as digits or an HTTP date, and nothing else ([`8b422ce`](https://github.com/internetdata/sdk-ruby/commit/8b422ced997413c0945f53966c7b6d7d5376733a))
- Carry the status when the download link answers 2xx, not its redirect ([`390b33c`](https://github.com/internetdata/sdk-ruby/commit/390b33cf9d8398dd740622aa4ee6995c1194e9e2))

## 2.5.2 - 2026-10-06

### Fixes

- Raise a 2xx that is not its answer as a retried server_error ([`0871929`](https://github.com/internetdata/sdk-ruby/commit/0871929b57df141e7bfbe06940490f18ff547868))

## 2.5.1 - 2026-10-04

### Fixes

- Re-pin the spec to 2026.10.03: metadata needs no license ([`0ddf019`](https://github.com/internetdata/sdk-ruby/commit/0ddf01954f7ec2da242381a787c2b1f190b566b0))

## 2.5.0 - 2026-09-29

### Features

- Add the authorization code sign-in, with PKCE ([`4996223`](https://github.com/internetdata/sdk-ruby/commit/4996223556280a0ae0558b3290b6284e8c4f8cb6))

## 2.4.1 - 2026-09-29

### Fixes

- README: link the evaluation request, not a mailbox ([`ef861c6`](https://github.com/internetdata/sdk-ruby/commit/ef861c69ea5f69ce07ec893fa2694c96e007a21b))

## 2.4.0 - 2026-09-27

### Features

- Re-pin the spec to 2026.09.26, adding its evaluation-sample fields ([`6c1becb`](https://github.com/internetdata/sdk-ruby/commit/6c1becb369451dcecfb95e4e0f8a41c63d8ab72a))

## 2.3.2 - 2026-09-24

### Fixes

- Refuse a timeout curl cannot hold, and cap every wait a server sets ([`2a754cf`](https://github.com/internetdata/sdk-ruby/commit/2a754cf93d60031313c5e25e243ccef5b26ea53a))
