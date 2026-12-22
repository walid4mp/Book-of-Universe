import { escapeHtml as h } from './util.js';

const shell = (title, body, { lang = 'ar', head = '' } = {}) => `<!doctype html><html lang="${lang}" dir="${lang === 'ar' ? 'rtl' : 'ltr'}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${h(title)}</title>${head}<style>
:root{color-scheme:light dark}body{font:17px/1.8 system-ui,"Segoe UI",Tahoma,sans-serif;margin:0;background:#fbfbfd;color:#171a24}main{max-width:44rem;margin:0 auto;padding:2.5rem 1.25rem}h1{font-size:1.7rem;line-height:1.3}h2{font-size:1.15rem;margin-top:2rem}a{color:#24409a}nav a{margin-inline-end:1rem}.btn{display:inline-block;background:#24409a;color:#fff;padding:.7rem 1.4rem;border-radius:.6rem;text-decoration:none}img{max-width:12rem;border-radius:.5rem}@media(prefers-color-scheme:dark){body{background:#10131c;color:#e6e8f0}a{color:#aab9ff}.btn{background:#aab9ff;color:#10131c}}</style></head><body><main>${body}</main></body></html>`;

export function bookPage(book, cfg) {
  if (!book) return shell('KAWN Library', '<h1>هذا الكتاب غير متاح</h1><p>Ce livre est indisponible · This book is not available.</p>');
  const link = `intent://book/${book.id}#Intent;scheme=com.kawn.library;package=${cfg.androidPackageName};end`;
  const head = `<meta property="og:type" content="book"><meta property="og:title" content="${h(book.title)}"><meta property="og:description" content="${h(String(book.description || '').slice(0, 200))}">${book.cover_url ? `<meta property="og:image" content="${h(book.cover_url)}">` : ''}`;
  const rtl = book.language === 'ar';
  return shell(book.title, `${/^https:\/\//.test(book.cover_url || '') ? `<img src="${h(book.cover_url)}" alt="">` : ''}<h1>${h(book.title)}</h1><p>${h(book.author_name)}</p><p>${h(book.description)}</p><p><a class="btn" href="${h(link)}">${rtl ? 'افتح في KAWN Library' : book.language === 'fr' ? 'Ouvrir dans KAWN Library' : 'Open in KAWN Library'}</a></p>`, { lang: book.language, head });
}

const DOCS = {
  privacy: {
    ar: ['سياسة الخصوصية', [
      ['البيانات التي نجمعها', 'البريد الإلكتروني والاسم والصورة التي تضيفها، والكتب التي تحفظها وتقدّم قراءتك وملاحظاتك وتقييماتك، ورمز الجهاز لإرسال الإشعارات، وحالة اشتراكك. لا نستلم بيانات بطاقتك البنكية؛ الدفع يتم عبر Google Play.'],
      ['كيف نستخدمها', 'لتشغيل حسابك ومزامنة قراءتك واقتراح الكتب وإرسال الإشعارات التي تسمح بها والتحقق من الاشتراك ومنع إساءة الاستخدام.'],
      ['الذكاء الاصطناعي', 'عند استخدام المساعد يُرسل سؤالك والمقطع المتعلق به إلى مزود الذكاء الاصطناعي لمعالجة الطلب. لا ترسل معلومات حساسة. لا نحفظ محادثات المساعد في قاعدة بياناتنا.'],
      ['مزودو الخدمة', 'Supabase (الحسابات والبيانات)، Render (الخادم)، Google (الذكاء الاصطناعي والإشعارات والدفع والإعلانات).'],
      ['الإعلانات', 'قد يعرض التطبيق إعلانات Google AdMob لغير المشتركين. تُطلب موافقتك حيث يلزم القانون ذلك.'],
      ['حقوقك', 'يمكنك تعديل بياناتك، وحذف حسابك وبياناته نهائياً من التطبيق: حسابي ← الأمان ← حذف الحساب.']]],
    fr: ['Politique de confidentialité', [
      ['Données collectées', 'Adresse e-mail, nom et photo que vous ajoutez, livres enregistrés, progression, notes et avis, jeton de l’appareil pour les notifications et état de l’abonnement. Nous ne recevons jamais vos données bancaires : le paiement passe par Google Play.'],
      ['Utilisation', 'Faire fonctionner votre compte, synchroniser la lecture, recommander des livres, envoyer les notifications autorisées, vérifier l’abonnement et prévenir les abus.'],
      ['Intelligence artificielle', 'Lorsque vous utilisez l’assistant, votre question et le passage concerné sont transmis au fournisseur d’IA. N’envoyez pas d’informations sensibles. Nous ne conservons pas ces conversations dans notre base.'],
      ['Prestataires', 'Supabase (comptes et données), Render (serveur), Google (IA, notifications, paiement, publicité).'],
      ['Publicité', 'L’application peut afficher des annonces Google AdMob aux non-abonnés. Votre consentement est demandé lorsque la loi l’exige.'],
      ['Vos droits', 'Vous pouvez modifier vos données et supprimer définitivement votre compte dans l’application : Compte → Sécurité → Supprimer le compte.']]],
    en: ['Privacy policy', [
      ['Data we collect', 'The e-mail, name and photo you add, saved books, reading progress, notes and reviews, a device token for notifications, and your subscription status. We never receive card details: payment is handled by Google Play.'],
      ['How we use it', 'To run your account, sync reading, recommend books, send the notifications you allow, verify subscriptions and prevent abuse.'],
      ['Artificial intelligence', 'When you use the assistant, your question and the related passage are sent to the AI provider. Do not send sensitive information. We do not store these conversations in our database.'],
      ['Service providers', 'Supabase (accounts and data), Render (server), Google (AI, notifications, payment, ads).'],
      ['Advertising', 'The app may show Google AdMob ads to non-subscribers. Consent is requested where the law requires it.'],
      ['Your rights', 'You can edit your data and permanently delete your account in the app: Account → Security → Delete account.']]],
  },
  terms: {
    ar: ['شروط الاستخدام', [
      ['الحساب', 'أنت مسؤول عن حماية حسابك وعن صحة بياناتك. قد نوقف الحسابات التي تخالف هذه الشروط.'],
      ['حقوق النشر', 'تبقى حقوق الكتب لأصحابها. لا يجوز نسخ الكتب أو تنزيلها أو إعادة توزيعها إلا حيث يتيح التطبيق ذلك صراحة. لا تنشر إلا ما تملك حقوقه أو لديك تصريح به. يمكن الإبلاغ عن أي انتهاك من صفحة الكتاب.'],
      ['الاشتراكات', 'تتجدد الاشتراكات تلقائياً عبر Google Play ما لم تُلغَ قبل موعد التجديد. تبقى المزايا حتى نهاية الفترة المدفوعة. الاسترداد وفق سياسة Google Play.'],
      ['المساعد الذكي', 'نتائجه اقتراحات آلية قد تخطئ، وليست بديلاً عن مراجعتك.'],
      ['السلوك', 'يُمنع المحتوى غير القانوني أو المسيء أو المضلل ومحاولات تجاوز حماية الخدمة.']]],
    fr: ['Conditions d’utilisation', [
      ['Compte', 'Vous êtes responsable de la sécurité de votre compte et de l’exactitude de vos données. Les comptes qui enfreignent ces conditions peuvent être suspendus.'],
      ['Droit d’auteur', 'Les livres restent la propriété de leurs ayants droit. Copie, téléchargement et redistribution sont interdits sauf lorsque l’application le permet expressément. Ne publiez que des œuvres dont vous détenez les droits. Toute atteinte peut être signalée depuis la page du livre.'],
      ['Abonnements', 'Les abonnements se renouvellent automatiquement via Google Play sauf annulation avant l’échéance. Les avantages restent actifs jusqu’à la fin de la période payée. Remboursements selon la politique de Google Play.'],
      ['Assistant IA', 'Ses réponses sont des suggestions automatiques pouvant contenir des erreurs.'],
      ['Conduite', 'Sont interdits les contenus illégaux, abusifs ou trompeurs et toute tentative de contourner la protection du service.']]],
    en: ['Terms of use', [
      ['Account', 'You are responsible for keeping your account secure and your details accurate. Accounts that break these terms may be suspended.'],
      ['Copyright', 'Books remain the property of their rights holders. Copying, downloading or redistributing is not allowed except where the app explicitly permits it. Publish only work you hold the rights to. Infringement can be reported from the book page.'],
      ['Subscriptions', 'Subscriptions renew automatically through Google Play unless cancelled before renewal. Benefits last until the end of the paid period. Refunds follow Google Play policy.'],
      ['AI assistant', 'Its answers are automated suggestions and can be wrong.'],
      ['Conduct', 'Illegal, abusive or misleading content and attempts to bypass service protections are prohibited.']]],
  },
  'delete-account': {
    ar: ['حذف الحساب', [['من التطبيق', 'حسابي ← الأمان ← حذف الحساب، ثم أكّد. يُحذف الحساب والملف الشخصي والمكتبة والملاحظات والكتب المنشورة نهائياً. تبقى سجلات الدفع دون ربطها بهويتك لأغراض محاسبية.'], ['اشتراك Google Play', 'حذف الحساب لا يلغي الاشتراك؛ ألغِه من متجر Google Play.']]],
    fr: ['Suppression du compte', [['Dans l’application', 'Compte → Sécurité → Supprimer le compte, puis confirmez. Le compte, le profil, la bibliothèque, les notes et les livres publiés sont supprimés définitivement. Les écritures de paiement sont conservées sans lien avec votre identité.'], ['Abonnement Google Play', 'La suppression du compte n’annule pas l’abonnement : annulez-le dans Google Play.']]],
    en: ['Delete your account', [['In the app', 'Account → Security → Delete account, then confirm. The account, profile, library, notes and published books are permanently deleted. Payment records are kept without a link to your identity.'], ['Google Play subscription', 'Deleting the account does not cancel the subscription: cancel it in Google Play.']]],
  },
};
export function legalPage(name, lang, cfg) {
  const l = ['ar', 'fr', 'en'].includes(lang) ? lang : 'ar'; const [title, sections] = DOCS[name][l];
  const contact = cfg.supportEmail ? `<p>${{ ar: 'للتواصل', fr: 'Contact', en: 'Contact' }[l]}: <a href="mailto:${h(cfg.supportEmail)}">${h(cfg.supportEmail)}</a></p>` : '';
  return shell(`${title} — KAWN Library`, `<nav><a href="?lang=ar">العربية</a><a href="?lang=fr">Français</a><a href="?lang=en">English</a></nav><h1>${title}</h1>${sections.map(([t, b]) => `<h2>${t}</h2><p>${b}</p>`).join('')}${contact}`, { lang: l });
}
export const LEGAL = Object.keys(DOCS);
