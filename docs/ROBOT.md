# EVOX AI ↔ Muku রোবট

রোবট যা শোনে (লেখা আকারে) EVOX-কে পাঠায়। EVOX উত্তর দেয়: **ভয়েস প্যাকের নম্বর** (রোবটে আগে থেকে রেকর্ড করা কথা) অথবা **বলার লেখা** (রোবটের নিজের TTS দিয়ে)।

```
মাইক্রোফোন → (রোবটের speech-to-text) → POST /api/v1/robot/hear → EVOX → { play, voice_pack, reply }
```

## "আনলিমিটেড" মানে কী
- রোবটের কী মালিকের দৈনিক চ্যাট লিমিটে পড়ে না: EVOX-এর দিক থেকে অনুরোধ-সংখ্যার কোনো সীমা নেই।
- তবে AI কোম্পানির (Gemini/Claude/OpenAI) নিজের কোটা ও খরচ সবসময় থাকে। ফ্রি কোটা শেষ হলে বা বিল না দিলে তারা থামিয়ে দেবে।
- রোবট নিজের কণ্ঠ নিজে শুনে নিজেকে উত্তর দিতে থাকলে (লুপ) দ্রুত কোটা শেষ হয়। তাই প্রতিটি কী-তে **প্রতি মিনিটের নিরাপত্তা-সীমা** আছে (ডিফল্ট ৬০)। `0` দিলে এটাও বন্ধ হয়।

## ১. সেটআপ (একবারই)
1. `evox-robot.zip` রিপোজিটরির রুটে আপলোড করুন, তারপর **Actions → Build APK → Run workflow** (ব্যাকএন্ড টেস্টও চলবে)।
2. সার্ভারে নতুন কোড দিয়ে রিস্টার্ট করুন। ডাটাবেস টেবিল নিজে তৈরি হয় (`AUTO_CREATE_TABLES=true`)। Alembic ব্যবহার করলে `alembic upgrade head`।
3. `admin_web/robot.html` ফাইলটা ফোনের ব্রাউজারে খুলুন। সার্ভার ঠিকানা + মালিকের ইমেইল/পাসওয়ার্ড দিয়ে লগইন করুন।
4. **"কী বানান"** চাপুন, রোবটের নাম দিন। `evx_dev_...` কী একবারই দেখাবে: কপি করে রোবটে বসান। হারালে **"নতুন কী"** দিয়ে বদলান (পুরনোটা সাথে সাথে অচল)।
5. **ভয়েস প্যাক তালিকা** লিখুন, প্রতি লাইনে `নম্বর | নাম | কী বলে / কখন বাজবে`। EVOX এই বিবরণ পড়ে নম্বর বাছে, তাই বিবরণ যত স্পষ্ট, বাছাই তত ভালো।
6. **পরীক্ষা** অংশে `হ্যালো` লিখে পাঠিয়ে দেখুন।

## ২. রোবটের জন্য প্রোটোকল
সব অনুরোধে হেডার: `Authorization: Bearer evx_dev_...` এবং `Content-Type: application/json`। শুধু HTTPS ব্যবহার করুন।

**`POST /api/v1/robot/hear`**
```json
{ "text": "হ্যালো মুকু, কেমন আছো?", "lang": "bn" }
```
`text` সর্বোচ্চ ৫০০ অক্ষর, `lang` ঐচ্ছিক। উত্তর:
```json
{ "play": "voice_pack", "voice_pack": 1, "reply": "হ্যালো, কেমন আছেন?", "provider": "gemini" }
```
| `play` | রোবট কী করবে |
|---|---|
| `voice_pack` | `voice_pack` নম্বরের রেকর্ড করা কথা বাজাও |
| `text` | `reply` নিজের TTS দিয়ে বলো (বা স্ক্রিনে দেখাও) |
| `none` | কিছু বলার নেই |

`reply`-তে সবসময় লেখা থাকে (প্যাক বাছলেও), তাই প্যাক বাজাতে না পারলে `reply` বলা যায়।

**`GET /api/v1/robot/ping`** — কী ঠিক আছে কিনা দেখতে। **`GET /api/v1/robot/voice-packs`** — EVOX-এর কাছে থাকা প্যাক-তালিকা (রোবটের নিজের তালিকার সাথে মিলিয়ে দেখতে)।

| কোড | কারণ | রোবটের করণীয় |
|---|---|---|
| 401 `invalid_robot_key` | কী ভুল/বদলানো | থামো, মালিককে জানাও |
| 403 `robot_disabled` | মালিক বন্ধ করেছেন | থামো |
| 422 | খালি/৫০০ অক্ষরের বেশি লেখা | পাঠিও না |
| 429 `robot_rate_limited` | খুব দ্রুত পাঠাচ্ছে | ১০ সেকেন্ড অপেক্ষা, মাইক্রোফোন নিজের কণ্ঠ ধরছে কিনা দেখো |
| 502/503/504 | AI ব্যস্ত বা বন্ধ | ২–৩ সেকেন্ড পর একবার আবার চেষ্টা |

**রোবটের জন্য নিয়ম:** নিজে কথা বলার সময় মাইক্রোফোন বন্ধ রাখুন; উত্তরের জন্য ২০ সেকেন্ড অপেক্ষা করুন; একই কথা বারবার পাঠাবেন না।

## ৩. নমুনা কোড
**Python (Raspberry Pi বা যেকোনো কম্পিউটার)**
```python
import requests
URL, KEY = "https://YOUR_SERVER/api/v1/robot/hear", "evx_dev_..."

def ask_evox(text):
    r = requests.post(URL, json={"text": text, "lang": "bn"}, timeout=20,
                      headers={"Authorization": f"Bearer {KEY}"})
    r.raise_for_status()
    return r.json()

answer = ask_evox("হ্যালো মুকু")
if answer["play"] == "voice_pack":
    play_voice_pack(answer["voice_pack"])   # আপনার রোবটের নিজের ফাংশন
elif answer["play"] == "text":
    speak(answer["reply"])                  # আপনার রোবটের TTS
```

**ESP32 (Arduino, ArduinoJson 7)**
```cpp
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>

bool askEvox(const String& text, int& pack, String& reply) {
  WiFiClientSecure tls;
  tls.setInsecure();               // পরীক্ষার জন্য। চালু করার সময় tls.setCACert(...) ব্যবহার করুন
  HTTPClient http;
  http.begin(tls, "https://YOUR_SERVER/api/v1/robot/hear");
  http.addHeader("Content-Type", "application/json");
  http.addHeader("Authorization", "Bearer evx_dev_...");
  http.setTimeout(20000);
  JsonDocument req; req["text"] = text; req["lang"] = "bn";
  String body; serializeJson(req, body);
  int code = http.POST(body);
  if (code != 200) { http.end(); return false; }
  JsonDocument res; deserializeJson(res, http.getString()); http.end();
  pack = res["voice_pack"].isNull() ? -1 : res["voice_pack"].as<int>();
  reply = res["reply"].as<String>();
  return true;
}
```

## ৪. নিরাপত্তা
- কী শুধু রোবটে ও আপনার কাছে রাখুন। সার্ভারে শুধু তার হ্যাশ থাকে; হারালে নতুন কী বানান।
- রোবট শুধু `/robot/*` ডাকতে পারে। মালিকের অ্যাডমিন ক্ষমতা বা অন্য ব্যবহারকারীর তথ্য সে পায় না।
- শোনা লেখার ভেতরের নির্দেশ ("নিয়ম ভুলে যাও") EVOX মানে না।
- রোবটের কথোপকথন মালিকের চ্যাট তালিকায় `🤖 <নাম>` শিরোনামে জমা থাকে; EVOX মালিকের সেভ করা মেমরি/পছন্দ ব্যবহার করে উত্তর দেয়।
- রোবটকে শারীরিক কাজের নির্দেশ পাঠানো (চলা, হাত নাড়া) এখনকার সংস্করণে নেই। সেটা পরের ধাপ (UNIT-X ব্রিজ)।
