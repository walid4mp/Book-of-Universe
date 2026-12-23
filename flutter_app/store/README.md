# مواد Google Play

لكل لغة (`ar`, `fr-FR`, `en-US`): العنوان، والوصف القصير، والوصف الكامل، وسبع صور عرض (1080×1920) في `images/phoneScreenshots`، والصورة الترويجية (1024×500). الأيقونة: `play_store_512.png`.
داخل كل صورة عرض لقطة حقيقية من التطبيق بالكتب المنشورة فيه، والأصل دون إطار في `images/screens`. أعد التقاطها إذا تغيّرت الواجهة.

## النشر

`publish.js` يرفع الحزمة والنصوص والصور في عملية واحدة: إما تُحفظ كلها أو لا يتغيّر شيء. يعمل من GitHub:
**Actions ← Test and build Android ← Run workflow**، ثم اختر الفرع وقيمة `deliver`:

| القيمة | ما يحدث بعد نجاح كل الاختبارات |
|---|---|
| `nowhere` | بناء واختبار فقط |
| `github-draft` | مسودة إصدار في GitHub تحمل APK وAAB، يراها أصحاب المستودع وحدهم |
| `play-closed-draft` | مسودة في مسار الاختبار المغلق، لا تصل إلى أحد |
| `play-closed` | إصدار للمختبرين، بعد اكتمال إعداد التطبيق في Play Console |
| `play-production-draft` | مسودة في مسار الإنتاج |
| `play-status` | لا يبني ولا يغيّر شيئاً: يعرض ما لدى Google Play لهذا التطبيق (الحزم والمسارات وحالة كل إصدار) |

الأسرار المطلوبة في GitHub (Settings ← Secrets and variables ← Actions):
`ANDROID_KEYSTORE_BASE64` و`ANDROID_KEYSTORE_PASSWORD` و`ANDROID_KEY_ALIAS` و`ANDROID_KEY_PASSWORD` و`PLAY_SERVICE_ACCOUNT_JSON`.
لا تضع أياً منها في المستودع: هو عام.

واجهة Google لا تنشئ التطبيق ولا تقبل أول حزمة: ينشئه صاحب الحساب في Play Console ويرفع أول AAB بيده، ثم يصبح ما بعده آلياً.

## قبل الإرسال للمراجعة

- [ ] بريد الدعم في صفحة حذف الحساب على whsto.com يُراجَع يومياً، لأن طلبات الحذف تصل إليه.
- [ ] الحزمة موقّعة بمفتاح الرفع، لا بمفتاح التجربة.
- [ ] بيانات حساب المراجعة مكتوبة في «App access»، لأن التطبيق يتطلب تسجيل الدخول.

## الإجابات في Play Console

| الحقل | القيمة |
|---|---|
| الاسم التقني | `com.kawn.library` |
| الفئة | Books & Reference |
| سياسة الخصوصية | `https://whsto.com/apps/kawn-library/privacy/` |
| رابط حذف الحساب | `https://whsto.com/apps/kawn-library/delete-account/` |
| الفئة العمرية المستهدفة | **18 فأكثر فقط**، ما دام المساعد يعمل عبر Gemini: [شروطه](https://ai.google.dev/gemini-api/terms) تمنع استخدامه في تطبيق يُحتمل أن يصل إليه من هم دون 18. لاختيار 13 فأكثر يلزم مزوّد آخر يسمح بذلك |
| محتوى من المستخدمين | نعم: كتب تُراجَع قبل نشرها، وآراء. الإبلاغ عن الكتاب أو الرأي أو الشخص، والحظر، موجودة **من البناء الذي يلي 122**؛ في 122 لا يوجد حظر ولا إبلاغ عن شخص، و[Google تشترطهما](https://support.google.com/googleplay/android-developer/answer/9876937) |
| محتوى بالذكاء الاصطناعي | نعم: مساعد نصي، مع زر إبلاغ على كل إجابة |
| صور المتجر المصنوعة بالذكاء الاصطناعي | [أشّر المربع](https://support.google.com/googleplay/android-developer/answer/17262077) عند رفع الأيقونة والصورة الترويجية: رُسمتا بأداة ذكاء اصطناعي. اللقطات من التطبيق نفسه، لكن أغلفة الكتب الظاهرة فيها صُنعت بالطريقة نفسها، فالأسلم التأشير عليها أيضاً |
| إعلانات | لا، ما دام AdMob غير مضبوط. غيّرها إلى نعم عند تفعيله |
| معرّف الإعلان | لا يُستخدم. يُحذف الإذن `AD_ID` من البناء ما دام AdMob غير مضبوط؛ عند تفعيله يعود، فغيّر الإجابة إلى نعم (الإعلانات) |
| الإقرار الصحي (Health apps) | اختر **My app doesn't provide any health features** وحده. فُحص الكود والقاعدة: لا ميزة صحية أو طبية أو رياضية، ولا بيانات صحية، ولا إذن Health Connect |
| الإقرار المالي (Financial features) | اختر **My app doesn't provide any financial features** وحده. لا قروض ولا تحويلات ولا محفظة ولا تداول ولا عملات رقمية ولا نقاط أو مكافآت. اشتراك المحتوى عبر Google Play لا يدخل في خيارات هذه الاستمارة، وهو غير مفعّل الآن أصلاً |
| تطبيق حكومي / أخباري | لا |
| بلدان التوزيع | يختارها صاحب الحساب. الاتحاد الأوروبي والمنطقة الاقتصادية الأوروبية وسويسرا وبريطانيا: فقط إن كان مفتاح Gemini على الخطة المدفوعة، بحسب الشروط نفسها |

### أمان البيانات

أسئلة البداية: يجمع بيانات؟ **نعم**. مشفّرة أثناء النقل؟ **نعم**. إنشاء الحساب: اسم مستخدم (بريد) وكلمة مرور. رابط حذف الحساب: الرابط أعلاه. حذف بعض البيانات دون الحساب: **لا** تُختر، فلا توجد صفحة ويب لها.

| القسم في الاستمارة | النوع | مشاركة | إلزامي | الغرض |
|---|---|---|---|---|
| Personal info | Name, Email address, User IDs | لا | نعم | App functionality, Account management |
| Personal info | Other info (نبذة الملف الشخصي) | لا | لا | App functionality |
| Photos and videos | Photos (صورة الحساب والأغلفة) | لا | لا | App functionality |
| Files and docs | Files and docs (كتاب PDF يرفعه الكاتب) | لا | لا | App functionality |
| App activity | App interactions (تقدّم القراءة والسجل) | لا | نعم | App functionality, Personalization |
| App activity | Other user-generated content (كتب، آراء، ملاحظات، بلاغات) | لا | لا | App functionality |
| App activity | Other actions (أسئلة المساعد) | انظر أدناه | لا | App functionality |

- أسئلة المساعد والمقطع المفتوح تُرسل إلى Google Gemini. على الخطة **المدفوعة** لا تُستخدم في تطوير منتجات Google، فهي معالجة لدى مزوّد خدمة: «مشاركة: لا». على الخطة **المجانية** تستخدمها Google لتطوير منتجاتها، فأجب «مشاركة: نعم».
- لا يُجمع الآن: معرّف الجهاز أو الإعلان، والموقع، وجهات الاتصال، وسجل الشراء، وسجلات الأعطال. أضف «Device or other IDs» عند تفعيل Firebase أو AdMob، و«Purchase history» عند إنشاء الاشتراكات.

### تصنيف المحتوى (IARC)

الفئة: مرجع أو أخبار أو تعليم. أجب بحسب المحتوى المنشور فعلاً:

| السؤال | الإجابة |
|---|---|
| عنف | نعم، خفيف ومكتوب فقط (قصص رعب وغموض، دون صور) |
| خوف | نعم، قصص رعب |
| محتوى جنسي أو عُري، ألفاظ نابية، مخدرات، قمار | لا |
| المستخدمون يتفاعلون أو ينشرون محتوى | نعم: كتب تُراجَع قبل النشر، وآراء، مع إبلاغ وحظر |
| مشاركة الموقع الجغرافي | لا |
| شراء رقمي | لا، ما دامت الاشتراكات غير منشأة في Google Play. تظهر في التطبيق تلقائياً بعد إنشائها، فغيّر الإجابة عندها |

### الوصول إلى التطبيق

اختر «All or some functionality is restricted»، وأضف حساب المراجعة مع هذه التعليمات:

> Sign in with the e-mail and password above on the first screen. All reader features are then available: open any book from Home, tap the assistant icon to ask about it. Account deletion: Account > Security > Delete account.

راجع هذه الإجابات قبل إرسالها: صاحب الحساب هو المسؤول عنها أمام Google.

## الاختبار المغلق

الحسابات الشخصية المنشأة بعد 13 نوفمبر 2023 تحتاج إلى 12 مختبِراً على الأقل، منضمّين 14 يوماً متواصلة، قبل طلب الإنتاج ([القاعدة](https://support.google.com/googleplay/android-developer/answer/14151465)). حسابات المؤسسات معفاة.

1. أنشئ مجموعة في Google Groups وأضفها إلى قائمة المختبرين، أو أدخل عناوينهم في قائمة بريد. ادعُ 15 إلى 20 شخصاً حقيقياً، فخروج واحد من 12 يوقف العد.
2. بعد قبول الإصدار أرسل رابط الانضمام: `https://play.google.com/apps/testing/com.kawn.library`
3. دوّن الملاحظات وما أُصلح بعدها: تسأل Google عنها عند طلب الإنتاج.

نص الدعوة:

> مرحباً، أحتاج مساعدتك في اختبار تطبيق «مكتبة الكون» قبل نشره: قصص عربية وقارئ ومساعد ذكي.
> 1. افتح الرابط بحساب Google على هاتفك واضغط «Become a tester»: https://play.google.com/apps/testing/com.kawn.library
> 2. ثبّت التطبيق من Google Play وأنشئ حساباً واقرأ قصة.
> 3. ابقَ منضمّاً 14 يوماً على الأقل، وافتحه كل بضعة أيام، وأخبرني بأي مشكلة.

> Bonjour, j'ai besoin de votre aide pour tester KAWN Library, une application d'histoires en arabe, avant sa publication. Ouvrez https://play.google.com/apps/testing/com.kawn.library avec votre compte Google, acceptez de devenir testeur, installez l'application et restez inscrit au moins 14 jours. Dites-moi ce qui ne va pas.

> Hi, could you help me test KAWN Library, an app of Arabic stories, before it launches? Open https://play.google.com/apps/testing/com.kawn.library with your Google account, become a tester, install the app and stay opted in for at least 14 days. Tell me about anything that goes wrong.

ما يُختبَر: إنشاء حساب، قراءة قصة ثم إغلاق التطبيق والعودة إلى الموضع نفسه، البحث، سؤال المساعد، كتابة رأي، الوضع الليلي، تغيير اللغة.
