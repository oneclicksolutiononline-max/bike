// The page behind a shared link: starts the download and says what comes next.
const TEXT = {
  en: {
    what: "Petrol, trips, service and papers of your bike in one app.", get: "Download My Bike", started: "The download has started.", size: "Version {v}, {m} MB",
    s1: "Keep the file", d1: "Chrome may say that the file could be harmful. It can say this for any app that does not come from the Play Store. If someone you trust sent you this link, tap \u201cDownload anyway\u201d.",
    s2: "Open it", d2: "Tap the file when the download is done. If your phone asks, allow your browser to install apps. That is needed only once.",
    s3: "Tap Install", d3: "Then open My Bike and sign in with Google. Later updates come inside the app.",
    old: "It does not install on an older phone?", full: "Take the larger file", other: "My Bike is for Android phones. Open this link on one.",
  },
  hi: {
    what: "आपकी बाइक का पेट्रोल, ट्रिप, सर्विस और कागज़, एक ही ऐप में।", get: "My Bike डाउनलोड करें", started: "डाउनलोड शुरू हो गया है।", size: "वर्शन {v}, {m} MB",
    s1: "फ़ाइल रखें", d1: "Chrome कह सकता है कि फ़ाइल नुकसान पहुंचा सकती है। Play Store के बाहर के किसी भी ऐप के लिए वह ऐसा कह सकता है। अगर यह लिंक किसी भरोसेमंद ने भेजा है, तो \u201cDownload anyway\u201d दबाएं।",
    s2: "उसे खोलें", d2: "डाउनलोड होने पर फ़ाइल दबाएं। फ़ोन पूछे तो ब्राउज़र को ऐप इंस्टॉल करने दें। यह सिर्फ़ एक बार चाहिए।",
    s3: "Install दबाएं", d3: "फिर My Bike खोलें और Google से साइन इन करें। आगे के अपडेट ऐप के अंदर ही आते हैं।",
    old: "पुराने फ़ोन पर इंस्टॉल नहीं हो रहा?", full: "बड़ी फ़ाइल लें", other: "My Bike Android फ़ोन के लिए है। यह लिंक उस पर खोलें।",
  },
  mr: {
    what: "तुमच्या बाईकचे पेट्रोल, ट्रिप, सर्व्हिस आणि कागदपत्रे, एकाच ॲपमध्ये.", get: "My Bike डाउनलोड करा", started: "डाउनलोड सुरू झाले आहे.", size: "आवृत्ती {v}, {m} MB",
    s1: "फाइल ठेवा", d1: "फाइल हानिकारक असू शकते असे Chrome म्हणू शकते. Play Store बाहेरच्या कोणत्याही ॲपसाठी ते असे म्हणू शकते. ही लिंक तुमच्या विश्वासाच्या व्यक्तीने पाठवली असेल तर \u201cDownload anyway\u201d दाबा.",
    s2: "ती उघडा", d2: "डाउनलोड झाल्यावर फाइलवर दाबा. फोनने विचारले तर ब्राउझरला ॲप इन्स्टॉल करू द्या. हे फक्त एकदाच लागते.",
    s3: "Install दाबा", d3: "मग My Bike उघडा आणि Google ने साइन इन करा. पुढचे अपडेट ॲपमध्येच येतात.",
    old: "जुन्या फोनवर इन्स्टॉल होत नाही?", full: "मोठी फाइल घ्या", other: "My Bike Android फोनसाठी आहे. ही लिंक त्यावर उघडा.",
  },
  ur: {
    what: "آپ کی بائیک کا پیٹرول، ٹرپ، سروس اور کاغذات، ایک ہی ایپ میں۔", get: "My Bike ڈاؤن لوڈ کریں", started: "ڈاؤن لوڈ شروع ہو گیا ہے۔", size: "ورژن {v}، {m} MB",
    s1: "فائل رکھیں", d1: "Chrome کہہ سکتا ہے کہ فائل نقصان پہنچا سکتی ہے۔ Play Store سے باہر کی کسی بھی ایپ کے لیے وہ ایسا کہہ سکتا ہے۔ اگر یہ لنک کسی بھروسے والے نے بھیجا ہے تو \u201cDownload anyway\u201d دبائیں۔",
    s2: "اسے کھولیں", d2: "ڈاؤن لوڈ ہونے پر فائل دبائیں۔ فون پوچھے تو براؤزر کو ایپ انسٹال کرنے دیں۔ یہ صرف ایک بار چاہیے۔",
    s3: "Install دبائیں", d3: "پھر My Bike کھولیں اور Google سے سائن ان کریں۔ آگے کے اپ ڈیٹ ایپ کے اندر ہی آتے ہیں۔",
    old: "پرانے فون پر انسٹال نہیں ہو رہا؟", full: "بڑی فائل لیں", other: "My Bike اینڈرائیڈ فون کے لیے ہے۔ یہ لنک اس پر کھولیں۔",
  },
};
const byId = (id) => document.getElementById(id), android = /Android/i.test(navigator.userAgent);
let info = null, started = false, lang = new URLSearchParams(location.search).get("l") || (navigator.languages || [navigator.language]).map((l) => l.slice(0, 2)).find((l) => TEXT[l]) || "en";
if (!TEXT[lang]) lang = "en";

function show() {
  const t = TEXT[lang];
  document.documentElement.lang = lang;
  document.documentElement.dir = lang === "ur" ? "rtl" : "ltr";
  byId("lang").value = lang;
  for (const e of document.querySelectorAll("[data-t]")) e.textContent = t[e.dataset.t];
  byId("now").textContent = [!android ? t.other : started ? t.started : "", info ? t.size.replace("{v}", info.version).replace("{m}", (info.bytes / 1048576).toFixed(0)) : ""].filter(Boolean).join(" ");
}
byId("lang").addEventListener("change", (e) => { lang = e.target.value; show(); });

async function begin() {
  // A phone with 32 bits needs the larger file; when it does not say, nearly all have 64.
  const say = await navigator.userAgentData?.getHighEntropyValues?.(["bitness"]).catch(() => null);
  const query = say?.bitness === "32" ? "?all=1" : "";
  byId("go").href = `/get/apk${query}`;
  fetch(`/get/info${query}`).then((r) => r.json()).then((d) => { if (d.ok && d.bytes) { info = d; show(); } }).catch(() => {});
  // Once for each visit, so that going back does not fetch it again.
  if (!android || sessionStorage.getItem("got")) return;
  sessionStorage.setItem("got", "1");
  setTimeout(() => { started = true; show(); location.href = byId("go").href; }, 900);
}
show();
begin();
