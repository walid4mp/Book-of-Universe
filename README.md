# KAWN LIBRARY | مكتبة الكون

منصة للكتب والروايات والكتّاب والقرّاء مع لجنة مراجعة أدبية.
Package ID: `com.kawn.library` · Backend: `book-of-universe.onrender.com`

## حالة المشروع (صريحة)

| المرحلة | الحالة |
|---|---|
| 1. قاعدة البيانات: الجداول + RLS + دوال سير العمل | **مكتوبة، لم تُختبر على Supabase بعد** |
| 2. هيكل Flutter + المصادقة + واجهة KAWN AI والمحادثة | **هيكل أولي؛ لم يُحلّل أو يُبنَ بعد** |
| 3. الرئيسية، الاستكشاف، الكتاب، القارئ | لم تبدأ |
| 4. محرر الكاتب + لجنة المراجعة | لم تبدأ |
| 5. المجتمع والرسائل والإشعارات (FCM) | لم تبدأ |
| Backend (Node بلا حزم): Gemini + FCM + اختبارات | **مكتوب، واجتاز الاختبارات بمحاكاة؛ لم يُختبر مع Gemini/FCM/Supabase الحقيقية** |
| 6. لوحة الإدارة | لم تبدأ |

لا تُعدّ أي ميزة مكتملة قبل اختبارها على مشروعك الحقيقي.

## إعداد Supabase (المرحلة 1)

1. أنشئ مشروعاً في https://supabase.com.
2. افتح **SQL Editor** وشغّل بالترتيب:
   `supabase/migrations/0001_schema.sql` ← `0002_rls.sql` ← `0003_workflow_rpc.sql`
3. **Authentication → Providers:** فعّل Email (مع تأكيد البريد) وGoogle.
4. سجّل حسابك من التطبيق، ثم شغّل في SQL Editor لإنشاء المدير الأول:
   ```sql
   select bootstrap_first_admin('your@email.com');
   ```
   الدالة تعمل مرة واحدة فقط، ولا يمكن استدعاؤها من التطبيق.
5. انسخ `.env.example` إلى `.env` واملأ `SUPABASE_URL` و`SUPABASE_ANON_KEY` (من Project Settings ← API).

## ما الذي يحمي الصلاحيات؟

- الأدوار في `user_roles` ولا توجد سياسة كتابة عليها للعميل؛ التسجيل يمنح `reader` أو `writer` فقط.
- `committee` لا يُمنح إلا عبر `accept_committee_invite` بدعوة صادرة من مدير (الهاش فقط مخزّن).
- حالات الكتاب تتغير عبر دوال خادم؛ محفّز يمنع الكاتب من نشر عمله بنفسه أو إبراز كتابه.
- اللجنة لا تملك صلاحية كتابة على `chapters`، فلا تعدّل النص الأصلي.
- مفاتيح service_role ومفاتيح الذكاء الاصطناعي تبقى في Render فقط.

## المفاتيح التي عليك توفيرها

راجع `.env.example`. لا تضع أي رمز أو مفتاح سري في المستودع، واستعمل GitHub Secrets (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `BACKEND_URL`) للبناء.

## Backend (Render)

- المجلد `backend/`، الاختبار: `cd backend && npm test`.
- المتغيرات على Render: `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `GEMINI_API_KEY`, `WEBHOOK_SECRET`, `FIREBASE_SERVICE_ACCOUNT_JSON`.
- مسارات: `POST /ai/{proofread|style|summarize|characters|contradictions|plot|ideas|repetition}` (للكاتب/اللجنة/المدير، بتوكن Supabase).
- الإشعارات: في Supabase ← Database ← Webhooks أنشئ Webhook على INSERT في `notifications` يستدعي `POST /webhooks/notification` مع الترويسة `x-webhook-secret`.

## تطبيق Flutter + KAWN AI

أصبح مجلد `flutter_app/` يحتوي تطبيق Flutter أولياً قابلاً للاستكمال، مع بوابة تسجيل دخول Supabase وصفحة مساعد ذكاء اصطناعي متصلة بخادم Render. الأدوات الحالية (16): التدقيق، تحسين الأسلوب، التلخيص، تحليل الشخصيات، كشف التناقضات، تقييم الحبكة، الأفكار، التكرار، الشرح، الترجمة، متابعة الكتابة، مخطط الفصول، اقتراح العناوين، ملخص الغلاف، أسئلة الفهم، ودليل القراءة.

### إعداد البناء

أضف GitHub Actions Secrets التالية: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `BACKEND_URL`. ينشئ سير العمل مجلد Android عبر `flutter create`، ثم ينفذ `flutter pub get` و`flutter analyze` و`flutter test` ويبني APK وAAB. لا يحتوي التطبيق على `service_role` أو مفتاح Gemini.

### إعداد الذكاء الاصطناعي على Render

ضع `GEMINI_API_KEY` و`GEMINI_MODEL` في Render. يجب أن تكون خدمة Backend متصلة بمشروع Supabase نفسه حتى تتحقق من جلسات المستخدمين وأدوارهم وحالة الحساب. صلاحيات المهام مفصولة حسب الدور: القارئ لأدوات الفهم والشرح والترجمة، الكاتب لأدوات التأليف، واللجنة للمراجعة، والمدير لجميع الأدوات.

**حدود النسخة الحالية:** واجهة AI وتكامل تسجيل الدخول وطلب AI موجودة في Flutter، لكن بقية وحدات المكتبة (الكتالوج، القارئ، المحرر، المجتمع، الرسائل ولوحة الإدارة) لا تزال تحتاج تنفيذ وربطاً واختبارات. لم يتم تشغيل Flutter SDK أو الاتصال بخدمات Supabase/Gemini الحقيقية في بيئة إنشاء هذه الحزمة.


## WHSTO AI (المساعد المركزي)

- محادثة عامة داخل التطبيق عبر `POST /ai/assistant`، متاحة لكل حساب نشط بعد التحقق من جلسة Supabase.
- قاعدة معرفة منظمة في `backend/src/knowledge.js` عن المطور ومحفظة WHSTO ومعلومات KAWN المعروفة. يجب تحديثها عند تأكيد أي تغيير في حالة تطبيق أو ميزة.
- يميّز المساعد بين الميزات الموجودة والمخطط لها، ولا يختلق أزراراً أو خطوات غير موجودة.
- يمكنه تصحيح الإملاء والكتابة والإجابة عن أسئلة الدعم. لا ينفذ تغيير كلمة المرور أو حذف الحساب؛ تدفقا الاستعادة والحذف غير موجودين في نسخة Flutter الحالية، لذلك يجب تطويرهما واختبارهما قبل إعطاء خطوات نهائية للمستخدمين.
- لا يمنح اسم المطور أو معرفته أي صلاحية إدارية. الأدوار تؤخذ من قاعدة البيانات فقط. لا ترسل كلمات مرور أو OTP أو رموز جلسات أو مفاتيح إلى المساعد.
- محادثة AI لا تُحفظ في قاعدة البيانات في هذه النسخة؛ سجلها محلي داخل الصفحة الحالية فقط.


## الاشتراكات والإعلانات (Monetization)

- Migration إضافية: `supabase/migrations/0004_monetization.sql` بعد 0001–0003.
- باقات ابتدائية: Free وKAWN Plus وKAWN Pro بخيارات شهرية/سنوية. الأسعار النهائية تُدار من Google Play Console وتظهر من المتجر؛ لا توجد أسعار مخترعة داخل التطبيق.
- `GET /monetization/config` يعرض الباقات النشطة وسياسة الإعلانات. `GET /billing/me` يعرض الاستحقاق الموثق.
- `POST /billing/google-play/verify` يتحقق من اشتراك Google Play عبر Android Publisher API قبل تفعيل Premium.
- `PATCH /admin/monetization/settings` للمدير فقط لتغيير تشغيل الإعلانات وحدودها وحد AI المجاني.
- حصة AI تُستهلك ذرياً عبر `consume_ai_quota`: المجاني حد يومي، والاشتراك المدفوع حد شهري حسب الخطة.
- يلزم في Render: `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` (ملف خدمة Google Play Developer API بصلاحية مناسبة) و`ANDROID_PACKAGE_NAME=com.kawn.library`. لا تضع JSON أو مفاتيح الخدمة في Flutter أو GitHub.
- في Google Play Console أنشئ اشتراكات بالمعرّفات `kawn_plus_monthly`, `kawn_pro_monthly`, `kawn_plus_yearly`, `kawn_pro_yearly`، واضبط الأسعار والبلدان والفترات والخطط الأساسية. لا يمكن إجراء شراء حقيقي قبل نشر المنتجات وإعداد حساب المطور والاختبار الداخلي.
- الإعلانات تستخدم Google Mobile Ads. معرّفات الاختبار الافتراضية مخصصة للاختبار فقط؛ أضف `ADMOB_APP_ID` و`ADMOB_BANNER_ANDROID` كـ GitHub Secrets لمعرّفات AdMob الفعلية. صفحة الاشتراكات تُخفي الإعلانات للمشتركين الذين لديهم استحقاق صالح.
- لا تفعّل الإعلانات الحقيقية قبل إنشاء تطبيق AdMob وربطه بمراجعة السياسات؛ لا تُظهر إعلانات اختبار على إصدار إنتاجي.

**حالة التحقق:** تمت إضافة تكاملات وواجهات وملفات SQL، لكن لم تُشغّل migration على Supabase الحقيقي، ولم تُختبر عمليات الشراء أو الإعلانات الحقيقية، ولم يُنفذ `flutter analyze` أو بناء APK/AAB في هذه البيئة.
