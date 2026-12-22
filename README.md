# KAWN LIBRARY | مكتبة الكون

مكتبة رقمية بالعربية والفرنسية والإنجليزية: قراءة نصوص وPDF، مساعد قراءة، نشر أعمال الكتّاب بعد مراجعة لجنة، اشتراكات Google Play، ولوحة إدارة.

Package ID: `com.kawn.library` · الخادم: `book-of-universe.onrender.com`

| المجلد | المحتوى |
|---|---|
| `flutter_app/` | تطبيق Flutter ومشروع Android |
| `backend/` | خادم Node 20+ بلا حزم خارجية: الذكاء الاصطناعي، التحقق من الشراء، الإشعارات، الملفات، حذف الحساب، صفحات الخصوصية والشروط والمشاركة |
| `supabase/` | الترحيلات بالترتيب، التراجع `rollback/`، واختبارات SQL |

## التشغيل والاختبار

```bash
cd backend && npm test
PGHOST=localhost PGUSER=postgres supabase/tests/run.sh      # قاعدة مؤقتة تُنشأ وتُحذف
cd flutter_app && flutter analyze && flutter test
flutter run --dart-define-from-file=../.env                 # انسخ .env.example إلى .env أولاً
```

كل دفعة إلى GitHub تشغّل هذه الاختبارات ثم تبني APK وAAB (Actions ← آخر تشغيل ← Artifacts).

## إعداد الإنتاج

**1. Supabase**
- مشروع جديد: شغّل `supabase/migrations/` بالترتيب. المشروع الحالي مُحدَّث حتى `0006`؛ ونسخة ما قبل التحديث في المخطط الخاص `kawn_backup`.
- المدير الأول: سجّل حسابك في التطبيق ثم نفّذ في SQL Editor: `select bootstrap_first_admin('بريدك');` (تعمل مرة واحدة ولا تُستدعى من التطبيق).
- Authentication ← URL Configuration ← Redirect URLs: أضف `com.kawn.library://login-callback`. دونها لا يعود تأكيد البريد واستعادة كلمة المرور إلى التطبيق.
- فعّل تأكيد البريد وLeaked password protection، واضبط SMTP خاصاً بك (المدمج محدود الإرسال).
- Google (اختياري): فعّل المزوّد ثم ضع `GOOGLE_SIGN_IN=true` في أسرار GitHub.
- Database ← Webhooks: عند INSERT في `notifications` استدعِ `POST https://الخادم/webhooks/notification` مع الترويسة `x-webhook-secret`.

**2. Render** — المتغيرات في `render.yaml` وشرحها في `.env.example`. الإلزامي: `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `GEMINI_API_KEY` (أو مزوّد `OPENAI_COMPAT_*`), `WEBHOOK_SECRET`.
مهمة يومية (تذكير الاشتراكات والتوصيات): `POST /jobs/daily` بالترويسة `x-webhook-secret` من أي مجدول.

**3. GitHub ← Settings ← Secrets ← Actions**

| السر | الغرض |
|---|---|
| `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `BACKEND_URL` | إلزامية؛ استعمل المفتاح العام فقط |
| `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | توقيع Google Play؛ دونها يُوقَّع البناء بمفتاح تجريبي |
| `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_SENDER_ID`, `FIREBASE_PROJECT_ID` | الإشعارات (ومعها `FIREBASE_SERVICE_ACCOUNT_JSON` على Render) |
| `ADMOB_APP_ID`, `ADMOB_BANNER_ANDROID` | الإعلانات؛ دونهما لا يظهر أي إعلان |

إنشاء مفتاح الرفع: `keytool -genkey -v -keystore upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload` ثم `base64 -w0 upload.jks`. احتفظ بنسخة منه خارج المستودع.

**4. Google Play** — أنشئ الاشتراكات `kawn_plus_monthly`, `kawn_pro_monthly`, `kawn_plus_yearly`, `kawn_pro_yearly`، وحساب خدمة بصلاحية الاشتراكات في `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`. الأسعار تأتي من المتجر، ولا تُفتح المزايا إلا بعد تحقق الخادم. للإشعارات الفورية: Pub/Sub push إلى `/webhooks/google-play?token=PLAY_WEBHOOK_SECRET`.
روابط السياسات: `/privacy`, `/terms`, `/delete-account` على الخادم؛ راجع نصها قانونياً واضبط `SUPPORT_EMAIL`.

## الصلاحيات

- الأدوار في `user_roles` ولا يكتبها العميل. كل دالة إدارية تتحقق من الدور داخل قاعدة البيانات، لا في الواجهة.
- الكتاب لا يُنشر إلا بعد موافقة اللجنة، ويُجمَّد محتواه من لحظة الإرسال.
- الفصول المدفوعة تحجبها سياسات RLS، وملفات PDF خاصة تُفتح بروابط موقّعة لعشر دقائق. النسخ والتنزيل بحسب ما يحدده صاحب الحق.
- مفاتيح `service_role` والذكاء الاصطناعي وGoogle Play على Render فقط.

## حدود معروفة

- جداول المنشورات والرسائل بين المستخدمين موجودة ومحميّة، لكن لا واجهة لها في التطبيق.
- الشراء الحقيقي والإشعارات والإعلانات تحتاج الحسابات أعلاه، ولم تُختبر على هاتف بعد.
