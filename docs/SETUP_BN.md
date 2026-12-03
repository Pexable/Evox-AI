# EVOX AI — Phase 1 সেটআপ (শুধু Android ফোন দিয়ে)

> সব কমান্ড/ফাইলের নাম হুবহু কপি করবেন। কোনো ধাপে এরর এলে **শেষ ২০–৩০ লাইনের এরর** আমাকে পাঠান।

## ১. GitHub-এ কোড তোলা

1. ফোনের Chrome-এ github.com খুলুন → নতুন রিপো বানান: নাম `evox-ai`, **"Add a README file" টিক দিন**।
2. রিপো পেজে **Add file → Upload files** চাপুন (বাটন না দেখলে Chrome মেনু থেকে **Desktop site** অন করুন)।
3. `evox-phase1.zip` ফাইলটি সিলেক্ট করে আপলোড দিন → **Commit changes**।
4. এবার দুটি workflow ফাইল হাতে বানাতে হবে (GitHub নিরাপত্তার কারণে zip থেকে এগুলো নিজে বসাতে দেয় না):
   - **Add file → Create new file**
   - নামের ঘরে লিখুন: `.github/workflows/unpack.yml`
   - নিচের বড় ঘরে `unpack.yml` ফাইলের পুরো লেখা পেস্ট করুন → **Commit changes**
   - একইভাবে নাম `.github/workflows/build-apk.yml` দিয়ে `build-apk.yml`-এর লেখা পেস্ট করুন → Commit।
5. **Actions** ট্যাব → বামে **Unpack uploaded zip** → **Run workflow** → zip নাম `evox-phase1.zip` রেখে সবুজ **Run workflow**।
   - ১ মিনিটের মধ্যে সবুজ টিক এলে রিপোতে `backend/`, `evox_app/`, `docs/` ফোল্ডার দেখবেন।

## ২. APK বানানো ও টেস্ট চালানো

1. **Actions → Build APK → Run workflow**।
2. ১০–১৫ মিনিট অপেক্ষা করুন। দুটি জব চলবে: `backend-tests` ও `build-apk`।
3. দুটোই সবুজ হলে রিপোর ডান পাশে **Releases → EVOX AI build 1 → app-release.apk** ডাউনলোড করে ইনস্টল করুন (Chrome-কে "Install unknown apps" অনুমতি দিতে হবে)।
4. লাল হলে: লাল জবটি খুলুন → যে ধাপে ❌ আছে সেটি খুলুন → শেষ ২০–৩০ লাইন কপি করে আমাকে দিন।

## ৩. ব্যাকএন্ড ফোনেই চালানো (Termux)

Termux **F-Droid** থেকে ইনস্টল করুন (Play Store-এরটা পুরনো)। তারপর:

```
pkg update -y
pkg install -y python git rust binutils clang make libffi openssl
git clone https://github.com/YOUR_USERNAME/evox-ai.git
cd evox-ai/backend
pip install -r requirements.txt
```

- রিপো private হলে `git clone` এ পাসওয়ার্ড চাইবে; তখন GitHub → Settings → Developer settings → Personal access tokens থেকে টোকেন বানিয়ে ইউজারনেমের জায়গায় টোকেন দিন। (এই রিপোতে কোনো সিক্রেট নেই — `.env` গিট থেকে বাদ।)
- `pip install` প্রথমবার ১০–২০ মিনিট লাগতে পারে (pydantic-core Termux-এ নিজে কম্পাইল হয়)। **এটা আমি এখানে টেস্ট করতে পারিনি**, তাই ফেল করলে এরর পাঠান।

`.env` ফাইল বানান (নিজের ইমেইল ও পাসওয়ার্ড বসান; পাসওয়ার্ড কমপক্ষে ১০ অক্ষর):

```
cp .env.example .env
python -c "import secrets; print(secrets.token_urlsafe(48))"
nano .env
```

`nano`-তে `ADMIN_EMAIL`, `ADMIN_PASSWORD`, `JWT_SECRET` (উপরের কমান্ডের আউটপুট) বদলান। সেভ: **CTRL → x → y → Enter** (Termux-এর CTRL বাটন এক্সট্রা কী সারিতে)।

সার্ভার চালু:

```
termux-wake-lock
uvicorn app.main:app --host 127.0.0.1 --port 8000
```

ব্রাউজারে `http://127.0.0.1:8000/health` খুললে `{"status":"ok",...}` দেখা গেলে সার্ভার ঠিক আছে। Termux বন্ধ করলে সার্ভারও বন্ধ হয়।

## ৪. অ্যাপে প্রথম লগইন

1. EVOX AI অ্যাপ খুলুন। সার্ভার ঠিকানা ডিফল্ট `http://127.0.0.1:8000` (ফোনেই সার্ভার থাকলে বদলাতে হবে না)।
2. **আপনার `ADMIN_EMAIL` ও `ADMIN_PASSWORD`** দিয়ে **Sign in**। (অ্যাডমিন অ্যাকাউন্ট সার্ভার চালুর সময় নিজে তৈরি হয়; Register দিয়ে বানানো যায় না।)
3. হোমে **Test server connection** চাপলে "Server replied OK" আসবে।

## ৫. ইউজার ইনভাইট, লিমিট, সাসপেন্ড (Phase 1-এ ব্রাউজার দিয়ে)

Flutter-এর Admin Panel Phase 2-তে আসছে। এখন Swagger পেজ দিয়ে করুন:

1. Chrome-এ `http://127.0.0.1:8000/docs` খুলুন।
2. **POST /api/v1/auth/login** → Try it out → ইমেইল/পাসওয়ার্ড দিয়ে Execute → রেসপন্স থেকে `access_token` কপি করুন।
3. ওপরে **Authorize** → টোকেন পেস্ট → Authorize (টোকেন ৩০ মিনিট চলে; পরে আবার লগইন করে নতুন টোকেন)।
4. কাজ:
   - ইনভাইট: **POST /api/v1/admin/allowed-emails** → `{"email":"friend@gmail.com"}`
   - ইউজার তালিকা: **GET /api/v1/admin/users**
   - সাসপেন্ড: **PATCH /api/v1/admin/users/{user_id}** → `{"status":"suspended"}` (আবার চালু: `"active"`)
   - লিমিট: ঐ একই PATCH-এ `{"daily_request_limit": 50, "daily_token_limit": 20000}`
   - আজকের ইউজেজ রিসেট: **POST /api/v1/admin/users/{user_id}/reset-usage**
5. ইনভাইট পাওয়া ব্যক্তি অ্যাপে **"I was invited: create account"** দিয়ে অ্যাকাউন্ট খুলবে। ইনভাইট ছাড়া ইমেইল পরিষ্কার মেসেজসহ আটকে যায়।

## ৬. নিরাপত্তা নোট

- API key / JWT secret শুধু সার্ভারের `.env`-এ থাকে; অ্যাপে কোনো সিক্রেট নেই। `.env` কখনো GitHub-এ তুলবেন না (`.gitignore`-এ বাদ আছে)।
- অ্যাডমিন চেক সার্ভারে হয় (ডাটাবেসের role + `ADMIN_EMAIL` মিল)। সাসপেন্ড করলে ইউজারের চালু টোকেনও সঙ্গে সঙ্গে অচল হয়।
- অ্যাপ এখন `http://` সার্ভারে কথা বলতে পারে (ফোনের লোকাল সার্ভারের জন্য)। ইন্টারনেটে সার্ভার দিলে **অবশ্যই `https://`** ব্যবহার করবেন।
- লগইনে ভুল পাসওয়ার্ড ৫ বার হলে ৫ মিনিট আটকে যায়। এই লিমিটার একটি সার্ভার প্রসেসের জন্য।

## ৭. যা এখনো টেস্ট হয়নি (সৎ তালিকা)

- সব কোড লেখা হয়েছে, কিন্তু আমার পরিবেশে প্যাকেজ ইনস্টল বন্ধ ছিল, তাই **pytest ও Flutter বিল্ড আমি চালাতে পারিনি**। Python কোডের সিনট্যাক্স ও পাসওয়ার্ড/টোকেন অংশ আলাদা করে চালিয়ে দেখেছি। বাকিটা GitHub Actions-এ প্রথমবার চলবে; ফেল করলে এরর পাঠান, লাইন ধরে ঠিক করব।
- Termux-এ ইনস্টল এবং ফোনে APK ইনস্টল আপনার ফোনেই যাচাই হবে।

---

## ৮. Phase 2a আপডেট: Gemini চ্যাট

### ক) GitHub আপডেট
1. রিপোর রুটে **Add file → Upload files** → `evox-phase2.zip` → Commit।
2. Actions → **Unpack uploaded zip** (লিংক: `/actions/workflows/unpack.yml`) → Run workflow → নামের ঘরে **`evox-phase2.zip`** লিখুন → Run।
3. সবুজ হলে **Build APK** চালান (বট-কমিট নিজে থেকে বিল্ড চালায় না)।
4. নতুন APK ইনস্টলের আগে **পুরনো EVOX AI অ্যাপ আনইনস্টল করুন** (প্রতিটি বিল্ডের সাইনিং কী আলাদা, তাই উপরে ইনস্টল হয় না)।

### খ) Termux আপডেট
Termux-এ সার্ভার চললে আগে **CTRL → c** দিয়ে থামান, তারপর:

```
cd ~/Evox-AI
```
```
git checkout -- backend/requirements.txt
```
```
git pull
```
```
cd backend
```
```
pip install -r requirements.txt
```

### গ) Gemini key বসানো (key শুধু সার্ভারে)
নিচের লাইনে `PASTE_KEY` এর জায়গায় **নতুন** key বসান (পুরনোটা AI Studio থেকে Delete করুন):

```
echo "GEMINI_API_KEY=PASTE_KEY" >> .env
```

সার্ভার চালু:

```
termux-wake-lock
```
```
uvicorn app.main:app --host 127.0.0.1 --port 8000
```

অ্যাপে **Chat with EVOX AI** চাপুন এবং একটি বার্তা পাঠান।

### ঘ) সম্ভাব্য সমস্যা (Termux উইন্ডোতে লগ দেখা যায়)
- `Gemini HTTP 404`: মডেলের নাম বদলেছে। `.env`-এর শেষে `GEMINI_MODEL=gemini-3.8-flash` যোগ করে সার্ভার আবার চালান।
- `Gemini HTTP 403` বা `API key not valid`: key ভুল বা মুছে ফেলা হয়েছে।
- `Gemini HTTP 429`: ফ্রি লিমিট শেষ, কিছুক্ষণ পরে চেষ্টা করুন।
- অ্যাপে "No AI brain is configured": `.env`-এ `GEMINI_API_KEY` বসেনি বা সার্ভার আবার চালু করা হয়নি।

---

## ৯. Phase 2b আপডেট: অ্যাপের ভেতরে Admin Panel

এই আপডেটে নতুন কোনো প্যাকেজ নেই, তাই Termux-এ `pip install` লাগবে না।

### ক) GitHub
1. রিপোর রুটে **Add file → Upload files** → `evox-phase2b.zip` → Commit।
2. `https://github.com/Pexable/Evox-AI/actions/workflows/unpack.yml` খুলে **Run workflow** → নামের ঘরে **`evox-phase2b.zip`** লিখে Run।
3. সবুজ হলে `https://github.com/Pexable/Evox-AI/actions/workflows/build-apk.yml` থেকে **Build APK** চালান।
4. পুরনো EVOX AI অ্যাপ **আনইনস্টল** করে Releases থেকে নতুন APK ইনস্টল করুন।

### খ) Termux
সার্ভার চলতে থাকলে **CTRL → c** দিয়ে থামান, তারপর:

```
cd ~/Evox-AI
```
```
git pull
```
```
cd backend
```
```
termux-wake-lock
```
```
uvicorn app.main:app --host 127.0.0.1 --port 8000
```

### গ) অ্যাপে পরীক্ষা
1. অ্যাডমিন ইমেইল-পাসওয়ার্ড দিয়ে Sign in করুন। হোমে এখন **Requests today: N (no limit)** দেখাবে।
2. **Admin panel** বাটন চাপুন। চারটি ট্যাব:
   - **Users:** ইউজারে ট্যাপ করে দৈনিক লিমিট বদলানো, আজকের ইউজেজ রিসেট, Suspend/Activate। আপনার নিজের (Owner) সারিতে কোনো লিমিট নেই।
   - **Invites:** ইমেইল ইনভাইট দেওয়া বা মুছে ফেলা। মুছলে ওই ইমেইলের অ্যাকাউন্ট থাকলে সেটা সাসপেন্ড হয়।
   - **Activity:** কে কখন কী করেছে (UTC সময়)।
   - **System:** কোন AI ব্রেইনে key বসানো আছে (key নিজে কখনো দেখানো হয় না)।
3. পরীক্ষা: Invites থেকে একটা ইমেইল যোগ করুন, Activity ট্যাবে `allowlist.add` দেখা গেলে ঠিক আছে।

---

## ১০. Phase 2c: চ্যাট হিস্টরি + সার্ভার অটো-স্টার্ট (Termux:Boot)

### ক) চ্যাট হিস্টরি
চ্যাট সার্ভারে আগে থেকেই সেভ হয়। এই আপডেটে অ্যাপে চ্যাট স্ক্রিনের ওপরে **History** আইকন এসেছে: পুরনো চ্যাট খুলে আবার চালিয়ে যাওয়া যায়, আর ডিলিটও করা যায়।
আপডেটের ধাপ আগের মতো: `evox-phase2c.zip` রুটে আপলোড → Unpack (নামের ঘরে `evox-phase2c.zip`) → Build APK → পুরনো অ্যাপ আনইনস্টল করে নতুন APK → Termux-এ `git pull` ও সার্ভার রিস্টার্ট (ধাপ ঘ দেখুন)।

### খ) কেন অটো-স্টার্ট দরকার
এখন সার্ভার চালু রাখতে প্রতিবার Termux খুলে কমান্ড দিতে হয়। ফোন রিস্টার্ট হলে বা Android Termux বন্ধ করে দিলে সার্ভারও বন্ধ হয়। **Termux:Boot** ফোন চালু হলে একটা স্ক্রিপ্ট নিজে চালায়। স্ক্রিপ্টে সার্ভার বন্ধ হলে ৫ সেকেন্ড পরে আবার চালু করার লুপ আছে।

### গ) সেটআপ (একবারই)
1. **Termux:Boot** ইনস্টল করুন। যে F-Droid থেকে Termux নিয়েছেন সেখান থেকেই নেবেন (Play Store থেকে নয়)। ইনস্টলের পর অ্যাপটা **একবার খুলুন**।
2. সার্ভারের উইন্ডোতে চালু সার্ভার থাকলে **CTRL → c** দিয়ে থামান।
3. Termux-এ এক এক করে দিন:

```
mkdir -p ~/.termux/boot
```
এবার এই পুরো ব্লকটা একসাথে পেস্ট করুন:
```
cat > ~/.termux/boot/start-evox.sh <<'EOF'
#!/data/data/com.termux/files/usr/bin/sh
termux-wake-lock
cd ~/Evox-AI/backend
while true; do
  uvicorn app.main:app --host 127.0.0.1 --port 8000 >> ~/evox-server.log 2>&1
  sleep 5
done
EOF
```
```
chmod +x ~/.termux/boot/start-evox.sh
```
4. রিবুট ছাড়াই এখন চালু করুন:
```
nohup sh ~/.termux/boot/start-evox.sh > /dev/null 2>&1 &
```
5. Chrome-এ `http://127.0.0.1:8000/health` খুলুন। `{"status":"ok","app":"EVOX AI"}` এলে সার্ভার চলছে।
6. ফোনের Settings → Apps → **Termux** → Battery → **Unrestricted**। **Termux:Boot**-এর জন্যও একই। কিছু ফোনে আলাদা "Auto-start" অনুমতিও দিতে হয়।
7. শেষে একবার ফোন রিস্টার্ট করে দেখুন, কিছু না করেই `/health` খোলে কি না।

### ঘ) আপডেটের পর সার্ভার রিস্টার্ট
```
cd ~/Evox-AI
```
```
git pull
```
```
pkill -f "uvicorn app.main"
```
লুপ ৫ সেকেন্ডে নতুন কোডে সার্ভার আবার চালু করবে। `pkill` না পেলে একবার `pkg install -y procps` দিন।

### ঙ) লগ দেখা ও বন্ধ করা
- লগ: `tail -n 30 ~/evox-server.log`
- পুরোপুরি বন্ধ: `pkill -f start-evox.sh` এবং তারপর `pkill -f "uvicorn app.main"`

### চ) সীমাবদ্ধতা
- এটা আমি আপনার ফোনে চালিয়ে দেখিনি। ফোনের কোম্পানিভেদে Android ব্যাকগ্রাউন্ড অ্যাপ বন্ধ করে দিতে পারে, তাই ধাপ ৬ জরুরি।
- সার্ভার ফোনে (`127.0.0.1`) চললে **শুধু আপনার ফোনের অ্যাপই সংযুক্ত হতে পারে।** ইনভাইট করা অন্য কেউ ব্যবহার করতে পারবে না। অন্যদের জন্য সার্ভার ক্লাউডে (সবসময় চালু, HTTPS) রাখতে হবে। সেটা আলাদা ধাপ, পরে দেখানো হবে।
