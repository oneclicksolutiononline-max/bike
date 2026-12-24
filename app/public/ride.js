// The page of whoever has been lent a vehicle: start the one trip, then say where it is until
// the owner ends it. Positions wait on this phone while there is no internet.
const TEXT = {
  en: {
    whoP: "{vehicle} of {owner}", hiP: "{person}, this link is yours. It stays good.", r3P: "Keep this page open and the screen on. Tap End the trip when you are back.", keepP: "With the screen off or another app open, the phone stops telling where the vehicle is.", end: "End the trip", ending: "Ending the trip", sure: "End the trip now?", month: "This month", used: "Petrol used", paid: "Petrol paid", get: "{owner} owes you", owe: "You owe {owner}", even: "Nothing is open between you",
    petrol: "I paid for petrol", amount: "Amount in rupees", litres: "Litres, if you know them", save: "Save", saved: "Saved.", bad: "Enter the amount.", more: "Enter the litres too.",
    who: "{owner} lends you {vehicle}", someone: "The owner", r1: "The trip starts when you tap Start. Ride wherever you need to go.", r2: "Until {owner} ends the trip, {owner} sees where the vehicle is, its route, distance and speed.", r3: "Keep this page open and the screen on. Only {owner} can end the trip.",
    name: "Your name", start: "Start the trip", starting: "Finding where you are", going: "{owner} can see this trip", weak: "Looking for GPS", offline: "No internet. It is sent when it is back.", unit: "km", time: "since the start",
    keep: "Keep this page open", keepWhy: "With the screen off or another app open, the phone stops telling where the vehicle is. {owner} ends the trip when you bring it back.",
    offT: "Turn on location", offD: "This trip needs the location of your phone all the time. Turn on Location in the quick settings, and allow it for this page if you are asked.", again: "Location is on now",
    denied: "Location is blocked for this page. Tap the sign next to the address, then Permissions, and allow Location.", needs: "The trip cannot start without location. Turn it on and tap again.", old: "This browser cannot tell where you are. Open the link in Chrome.",
    busy: "Another trip is running on this vehicle. Ask {owner} to end it first.", other: "This trip is already running on another phone.", resume: "Go on with the trip here", net: "No internet. Try again.",
    overT: "The trip has ended", overD: "Thank you. Your location is no longer sent, and this link no longer works.", goneT: "This link no longer works", goneD: "It was used already, taken back or too old. Ask the owner for a new one.",
    appT: "Want to lock the phone?", appD: "In the My Bike app the trip goes on with the phone locked. No sign-in needed.", appGo: "Open in the My Bike app", appGet: "Get the app first, then open this link again", movedT: "The trip goes on in the app", movedD: "You can close this page and lock the phone.",
  },
  hi: {
    whoP: "{owner} की {vehicle}", hiP: "{person}, यह लिंक आपका है। यह हमेशा चलेगा।", r3P: "यह पेज खुला और स्क्रीन चालू रखें। लौटने पर ट्रिप खत्म करें दबाएँ।", keepP: "स्क्रीन बंद हो या दूसरा ऐप खुला हो, तो फ़ोन गाड़ी की जगह बताना बंद कर देता है।", end: "ट्रिप खत्म करें", ending: "ट्रिप खत्म हो रही है", sure: "ट्रिप अभी खत्म करें?", month: "इस महीने", used: "इस्तेमाल पेट्रोल", paid: "भरा हुआ पेट्रोल", get: "{owner} से मिलने हैं", owe: "{owner} को देने हैं", even: "आप दोनों का हिसाब बराबर है",
    petrol: "मैंने पेट्रोल के पैसे दिए", amount: "रुपये", litres: "लीटर, अगर पता हो", save: "सेव करें", saved: "सेव हो गया।", bad: "रकम लिखें।", more: "लीटर भी लिखें।",
    who: "{owner} ने आपको {vehicle} दी है", someone: "मालिक", r1: "शुरू करें दबाते ही ट्रिप शुरू होगी। जहाँ जाना है जाइए।", r2: "{owner} ट्रिप खत्म करे तब तक उसे गाड़ी कहाँ है, रास्ता, दूरी और स्पीड दिखेगी।", r3: "यह पेज खुला और स्क्रीन चालू रखें। ट्रिप सिर्फ़ {owner} खत्म कर सकता है।",
    name: "आपका नाम", start: "ट्रिप शुरू करें", starting: "आप कहाँ हैं, ढूँढ रहे हैं", going: "{owner} यह ट्रिप देख सकता है", weak: "GPS ढूँढ रहे हैं", offline: "इंटरनेट नहीं है। आते ही भेजा जाएगा।", unit: "km", time: "शुरू से",
    keep: "यह पेज खुला रखें", keepWhy: "स्क्रीन बंद हो या दूसरा ऐप खुला हो, तो फ़ोन गाड़ी की जगह बताना बंद कर देता है। गाड़ी लौटाने पर {owner} ट्रिप खत्म करेगा।",
    offT: "लोकेशन चालू करें", offD: "इस ट्रिप में आपके फ़ोन की लोकेशन हर समय चाहिए। ऊपर की क्विक सेटिंग से Location चालू करें, और पूछे तो इस पेज को इजाज़त दें।", again: "लोकेशन चालू कर दी",
    denied: "इस पेज के लिए लोकेशन बंद है। पते के पास का निशान दबाएँ, फिर Permissions, और Location को Allow करें।", needs: "लोकेशन के बिना ट्रिप शुरू नहीं होगी। चालू करके फिर दबाएँ।", old: "यह ब्राउज़र आपकी जगह नहीं बता सकता। लिंक Chrome में खोलें।",
    busy: "इस गाड़ी पर दूसरी ट्रिप चालू है। पहले {owner} से उसे खत्म करने को कहें।", other: "यह ट्रिप दूसरे फ़ोन पर चालू है।", resume: "ट्रिप यहाँ जारी रखें", net: "इंटरनेट नहीं है। फिर कोशिश करें।",
    overT: "ट्रिप खत्म हुई", overD: "धन्यवाद। अब आपकी लोकेशन नहीं भेजी जाती, और यह लिंक अब नहीं चलेगा।", goneT: "यह लिंक अब नहीं चलता", goneD: "यह इस्तेमाल हो चुका है, वापस लिया गया है या पुराना है। मालिक से नया लिंक माँगें।",
    appT: "फ़ोन लॉक करना है?", appD: "My Bike ऐप में फ़ोन लॉक होने पर भी ट्रिप चलती रहती है। साइन इन की ज़रूरत नहीं।", appGo: "My Bike ऐप में खोलें", appGet: "पहले ऐप लें, फिर यह लिंक दोबारा खोलें", movedT: "ट्रिप ऐप में चल रही है", movedD: "यह पेज बंद करके फ़ोन लॉक कर सकते हैं।",
  },
  mr: {
    whoP: "{owner} यांची {vehicle}", hiP: "{person}, ही लिंक तुमची आहे. ती कायम चालते.", r3P: "हे पान उघडे आणि स्क्रीन चालू ठेवा. परत आलात की ट्रिप संपवा दाबा.", keepP: "स्क्रीन बंद झाली किंवा दुसरे ॲप उघडले, तर गाडी कुठे आहे ते फोन सांगत नाही.", end: "ट्रिप संपवा", ending: "ट्रिप संपवत आहे", sure: "ट्रिप आत्ता संपवायची?", month: "या महिन्यात", used: "वापरलेले पेट्रोल", paid: "भरलेले पेट्रोल", get: "{owner} यांच्याकडून येणे", owe: "{owner} यांना देणे", even: "तुम्हा दोघांचा हिशोब बरोबर आहे",
    petrol: "मी पेट्रोलचे पैसे दिले", amount: "रुपये", litres: "लिटर, माहीत असतील तर", save: "सेव्ह करा", saved: "सेव्ह झाले.", bad: "रक्कम टाका.", more: "लिटरही टाका.",
    who: "{owner} यांनी तुम्हाला {vehicle} दिली आहे", someone: "मालक", r1: "सुरू करा दाबले की ट्रिप सुरू होते. जिकडे जायचे तिकडे जा.", r2: "{owner} ट्रिप संपवेपर्यंत त्यांना गाडी कुठे आहे, रस्ता, अंतर आणि स्पीड दिसेल.", r3: "हे पान उघडे आणि स्क्रीन चालू ठेवा. ट्रिप फक्त {owner} संपवू शकतात.",
    name: "तुमचे नाव", start: "ट्रिप सुरू करा", starting: "तुम्ही कुठे आहात ते शोधत आहे", going: "{owner} यांना ही ट्रिप दिसते", weak: "GPS शोधत आहे", offline: "इंटरनेट नाही. आले की पाठवले जाईल.", unit: "km", time: "सुरू झाल्यापासून",
    keep: "हे पान उघडे ठेवा", keepWhy: "स्क्रीन बंद झाली किंवा दुसरे ॲप उघडले, तर गाडी कुठे आहे ते फोन सांगत नाही. गाडी परत दिली की {owner} ट्रिप संपवतील.",
    offT: "लोकेशन चालू करा", offD: "या ट्रिपला तुमच्या फोनचे लोकेशन सतत लागते. वरच्या क्विक सेटिंगमधून Location चालू करा, आणि विचारले तर या पानाला परवानगी द्या.", again: "लोकेशन चालू केले",
    denied: "या पानासाठी लोकेशन बंद आहे. पत्त्याशेजारचे चिन्ह दाबा, मग Permissions, आणि Location ला Allow करा.", needs: "लोकेशनशिवाय ट्रिप सुरू होत नाही. ते चालू करा आणि पुन्हा दाबा.", old: "हा ब्राउझर तुम्ही कुठे आहात ते सांगू शकत नाही. लिंक Chrome मध्ये उघडा.",
    busy: "या गाडीवर दुसरी ट्रिप चालू आहे. आधी {owner} यांना ती संपवायला सांगा.", other: "ही ट्रिप दुसऱ्या फोनवर चालू आहे.", resume: "ट्रिप इथे पुढे चालू ठेवा", net: "इंटरनेट नाही. पुन्हा प्रयत्न करा.",
    overT: "ट्रिप संपली", overD: "धन्यवाद. आता तुमचे लोकेशन पाठवले जात नाही, आणि ही लिंक आता चालणार नाही.", goneT: "ही लिंक आता चालत नाही", goneD: "ती वापरली गेली आहे, मागे घेतली आहे किंवा जुनी आहे. मालकाकडून नवीन लिंक मागा.",
    appT: "फोन लॉक करायचा आहे?", appD: "My Bike ॲपमध्ये फोन लॉक असला तरी ट्रिप चालू राहते. साइन इन लागत नाही.", appGo: "My Bike ॲपमध्ये उघडा", appGet: "आधी ॲप घ्या, मग ही लिंक पुन्हा उघडा", movedT: "ट्रिप ॲपमध्ये चालू आहे", movedD: "हे पान बंद करून फोन लॉक करू शकता.",
  },
  ur: {
    whoP: "{owner} کی {vehicle}", hiP: "{person}، یہ لنک آپ کا ہے۔ یہ ہمیشہ چلے گا۔", r3P: "یہ صفحہ کھلا اور اسکرین چالو رکھیں۔ واپس آ کر ٹرپ ختم کریں دبائیں۔", keepP: "اسکرین بند ہو یا دوسری ایپ کھلی ہو تو فون گاڑی کی جگہ بتانا بند کر دیتا ہے۔", end: "ٹرپ ختم کریں", ending: "ٹرپ ختم ہو رہی ہے", sure: "ٹرپ ابھی ختم کریں؟", month: "اس مہینے", used: "استعمال شدہ پیٹرول", paid: "بھرا ہوا پیٹرول", get: "{owner} سے ملنے ہیں", owe: "{owner} کو دینے ہیں", even: "آپ دونوں کا حساب برابر ہے",
    petrol: "میں نے پیٹرول کے پیسے دیے", amount: "روپے", litres: "لیٹر، اگر معلوم ہوں", save: "محفوظ کریں", saved: "محفوظ ہو گیا۔", bad: "رقم لکھیں۔", more: "لیٹر بھی لکھیں۔",
    who: "{owner} نے آپ کو {vehicle} دی ہے", someone: "مالک", r1: "شروع کریں دباتے ہی ٹرپ شروع ہو گی۔ جہاں جانا ہے جائیں۔", r2: "جب تک {owner} ٹرپ ختم نہ کریں، انہیں گاڑی کی جگہ، راستہ، فاصلہ اور رفتار نظر آئے گی۔", r3: "یہ صفحہ کھلا اور اسکرین چالو رکھیں۔ ٹرپ صرف {owner} ختم کر سکتے ہیں۔",
    name: "آپ کا نام", start: "ٹرپ شروع کریں", starting: "آپ کی جگہ ڈھونڈ رہے ہیں", going: "{owner} یہ ٹرپ دیکھ سکتے ہیں", weak: "GPS ڈھونڈ رہے ہیں", offline: "انٹرنیٹ نہیں ہے۔ آتے ہی بھیجا جائے گا۔", unit: "km", time: "شروع سے",
    keep: "یہ صفحہ کھلا رکھیں", keepWhy: "اسکرین بند ہو یا دوسری ایپ کھلی ہو تو فون گاڑی کی جگہ بتانا بند کر دیتا ہے۔ گاڑی واپس کرنے پر {owner} ٹرپ ختم کریں گے۔",
    offT: "لوکیشن چالو کریں", offD: "اس ٹرپ کو آپ کے فون کی لوکیشن ہر وقت چاہیے۔ اوپر کی کوئیک سیٹنگ سے Location چالو کریں، اور پوچھے تو اس صفحے کو اجازت دیں۔", again: "لوکیشن چالو کر دی",
    denied: "اس صفحے کے لیے لوکیشن بند ہے۔ پتے کے پاس کا نشان دبائیں، پھر Permissions، اور Location کو Allow کریں۔", needs: "لوکیشن کے بغیر ٹرپ شروع نہیں ہو گی۔ چالو کر کے دوبارہ دبائیں۔", old: "یہ براؤزر آپ کی جگہ نہیں بتا سکتا۔ لنک Chrome میں کھولیں۔",
    busy: "اس گاڑی پر دوسری ٹرپ چالو ہے۔ پہلے {owner} سے اسے ختم کرنے کو کہیں۔", other: "یہ ٹرپ دوسرے فون پر چالو ہے۔", resume: "ٹرپ یہاں جاری رکھیں", net: "انٹرنیٹ نہیں ہے۔ دوبارہ کوشش کریں۔",
    overT: "ٹرپ ختم ہو گئی", overD: "شکریہ۔ اب آپ کی لوکیشن نہیں بھیجی جاتی، اور یہ لنک اب نہیں چلے گا۔", goneT: "یہ لنک اب نہیں چلتا", goneD: "یہ استعمال ہو چکا ہے، واپس لیا گیا ہے یا پرانا ہے۔ مالک سے نیا لنک مانگیں۔",
    appT: "فون لاک کرنا ہے؟", appD: "My Bike ایپ میں فون لاک ہونے پر بھی ٹرپ چلتی رہتی ہے۔ سائن اِن کی ضرورت نہیں۔", appGo: "My Bike ایپ میں کھولیں", appGet: "پہلے ایپ لیں، پھر یہ لنک دوبارہ کھولیں", movedT: "ٹرپ ایپ میں چل رہی ہے", movedD: "یہ صفحہ بند کر کے فون لاک کر سکتے ہیں۔",
  },
};
const android = /Android/i.test(navigator.userAgent), id = (x) => document.getElementById(x), token = location.hash.slice(1);
const store = {
  get: (k) => { try { return JSON.parse(localStorage.getItem(`ride:${token}:${k}`)); } catch { return null; } },
  set: (k, v) => { try { localStorage.setItem(`ride:${token}:${k}`, JSON.stringify(v)); } catch { /* full or private: it stays in memory */ } },
  clear: () => { try { for (const k of ["key", "wait"]) localStorage.removeItem(`ride:${token}:${k}`); } catch { /* nothing kept */ } },
};
let lang = new URLSearchParams(location.search).get("l") || (navigator.languages || [navigator.language]).map((l) => l.slice(0, 2)).find((l) => TEXT[l]) || "en";
if (!TEXT[lang]) lang = "en";
const makeKey = () => [...crypto.getRandomValues(new Uint8Array(16))].map((b) => b.toString(16).padStart(2, "0")).join("");
const key = store.get("key") || makeKey();
let trip = null, page = "", why = "", busy = false, waiting = store.get("wait") || [], sending = false, watch = null, lock = null, said = "";
let lastFix = 0, speed = 0, offline = false, off = null, startedAt = 0, metres = 0;

const say = (k) => (TEXT[lang][k] || "").replaceAll("{owner}", trip?.owner || TEXT[lang].someone).replaceAll("{vehicle}", trip?.vehicle || "My Bike").replaceAll("{person}", trip?.person?.name || "");
const rupees = (paise) => `₹${(Math.abs(paise) / 100).toLocaleString("en-IN", { maximumFractionDigits: 0 })}`;
function draw() {
  document.documentElement.lang = lang;
  document.documentElement.dir = lang === "ur" ? "rtl" : "ltr";
  id("lang").value = lang;
  for (const p of ["ready", "riding", "over"]) id(p).hidden = page !== p;
  for (const e of document.querySelectorAll("[data-t]")) e.textContent = say(e.dataset.t);
  for (const e of document.querySelectorAll("[data-app]")) e.hidden = !android || !trip || busy;
  for (const e of document.querySelectorAll("[data-get]")) e.href = `/get?l=${lang}`;
  // Named by its package, so that no other app can take the link; without it the download opens.
  for (const e of document.querySelectorAll("[data-open]")) e.href = `intent://ride/${token}?k=${key}&l=${lang}#Intent;scheme=mybike;package=com.mybike.my_bike;S.browser_fallback_url=${encodeURIComponent(`${location.origin}/get?l=${lang}`)};end`;
  id("off").hidden = !(page === "riding" && off);
  if (page === "ready") {
    const own = trip.person;
    for (const [e, k] of [["who", own ? "whoP" : "who"], ["r1", "r1"], ["r2", "r2"], ["r3", own ? "r3P" : "r3"], ["askName", "name"], ["hi", "hiP"], ["monthT", "month"], ["usedT", "used"], ["paidT", "paid"], ["petrol", "petrol"], ["amountT", "amount"], ["litresT", "litres"], ["save", "save"]]) id(e).textContent = say(k);
    for (const e of ["hi", "account"]) id(e).hidden = !own;
    if (own) {
      id("month").textContent = `${(own.month_m / 1000).toFixed(1)} km`;
      id("used").textContent = rupees(own.month_cost_paise);
      id("paid").textContent = rupees(own.month_petrol_paise);
      const open = Math.abs(own.balance_paise) >= 100;
      id("balanceT").textContent = say(!open ? "even" : own.balance_paise > 0 ? "get" : "owe");
      id("balance").textContent = open ? rupees(own.balance_paise) : "";
      id("said").textContent = said && say(said);
    }
    id("number").textContent = trip.number || "";
    id("ask").hidden = !!trip.rider_name || trip.status === "riding";
    id("start").textContent = say(busy ? "starting" : trip.status === "riding" ? "resume" : "start");
    id("start").disabled = busy;
    id("why").textContent = why && say(why);
  } else if (page === "riding") {
    const quiet = Date.now() - lastFix > 20000, sec = Math.max(0, Math.floor((Date.now() - startedAt) / 1000)), two = (n) => String(n).padStart(2, "0");
    id("signal").textContent = say(offline ? "offline" : quiet ? "weak" : "going");
    id("riding").classList.toggle("weak", offline || quiet);
    id("km").textContent = (metres / 1000).toFixed(metres < 99950 ? 1 : 0);
    id("time").textContent = sec < 3600 ? `${Math.floor(sec / 60)}:${two(sec % 60)}` : `${Math.floor(sec / 3600)}:${two(Math.floor(sec / 60) % 60)}:${two(sec % 60)}`;
    id("speed").textContent = quiet ? "0" : Math.round(speed * 3.6);
    for (const [e, k] of [["unit", "unit"], ["timeT", "time"], ["keep", "keep"], ["keepWhy", trip.person ? "keepP" : "keepWhy"], ["end", busy ? "ending" : "end"], ["offT", "offT"], ["again", "again"]]) id(e).textContent = say(k);
    id("end").parentElement.hidden = !trip.person;
    id("end").disabled = busy;
    id("offD").textContent = say(off === "denied" ? "denied" : "offD");
  } else if (page === "over") {
    id("overT").textContent = say(trip?.moved ? "movedT" : trip?.ended ? "overT" : "goneT");
    id("overD").textContent = say(trip?.moved ? "movedD" : trip?.ended ? "overD" : "goneD");
  }
}

async function ask(what, body, more = {}) {
  const r = await fetch(`/api/ride${what}`, {
    method: body ? "POST" : "GET", cache: "no-store", ...more,
    headers: { "X-Ride": token, ...(body ? { "Content-Type": "application/json" } : { "X-Ride-Phone": key }) }, body: body && JSON.stringify({ key, now: Date.now(), ...body }),
  });
  const d = await r.json().catch(() => ({}));
  // Ended by the owner. A link of one's own stays good for the next trip.
  if (r.status === 410 && d.person) { stop(); await look(); }
  else if (r.status === 410) finish(page === "riding" || trip?.mine);
  return { ok: r.ok, status: r.status, ...d };
}

function stop() {
  if (watch !== null) navigator.geolocation.clearWatch(watch);
  watch = null;
  lock?.release?.().catch(() => {});
  store.clear();
  waiting = [];
  off = null;
}

function finish(ended, moved = false) {
  stop();
  trip = { ...trip, ended, moved };
  page = "over";
  draw();
}

const fixOf = (p) => [Math.min(p.timestamp, Date.now()), p.coords.latitude, p.coords.longitude, p.coords.speed ?? null, p.coords.accuracy];
const where = () => new Promise((ok, no) => navigator.geolocation.getCurrentPosition(ok, no, { enableHighAccuracy: true, timeout: 25000, maximumAge: 5000 }));

async function start() {
  if (!navigator.geolocation) { why = "old"; return draw(); }
  busy = true; why = "";
  // Asked for while the tap is still fresh, which some browsers insist on.
  stayAwake();
  draw();
  try {
    const p = await where(), r = await ask("/start", { lang, name: id("name").value, fixes: [fixOf(p)] });
    if (r.ok) { store.set("key", key); await look(); } else if (page !== "over") why = r.busy ? "busy" : r.other ? "other" : r.location ? "needs" : "net";
  } catch (e) {
    why = e?.code === 1 ? "denied" : e?.code ? "needs" : "net";
  }
  busy = false;
  draw();
}

function ride() {
  page = "riding";
  startedAt = Date.now() - (Date.parse(trip.now) - Date.parse(trip.started_at));
  metres = trip.distance_m;
  lastFix = Date.now();
  store.set("key", key);
  follow();
  stayAwake();
  draw();
}

function follow() {
  if (watch !== null) navigator.geolocation.clearWatch(watch);
  watch = navigator.geolocation.watchPosition((p) => {
    const f = fixOf(p), last = waiting.at(-1);
    if (off) { off = null; send(); }
    lastFix = Date.now();
    speed = f[3] ?? 0;
    // Two a second tell nothing more than one every two seconds.
    if (!last || f[0] - last[0] >= 2000) {
      waiting.push(f);
      // A whole day without internet still fits; then every other one is enough.
      if (waiting.length > 20000) waiting = waiting.filter((_, i) => i % 2);
      if (waiting.length % 5 === 0) store.set("wait", waiting);
    }
    draw();
  }, (e) => {
    // 3 is only slow; the others mean that somebody has to do something.
    if (e.code === 3) return;
    if (!off) { navigator.vibrate?.([500, 200, 500]); setTimeout(send, 0); }
    off = e.code === 1 ? "denied" : "off";
    draw();
  }, { enableHighAccuracy: true, maximumAge: 2000, timeout: 30000 });
}

async function send(signal) {
  if (page !== "riding" || sending) return;
  sending = true;
  const part = waiting.slice(0, 400);
  try {
    const r = await ask("/fixes", { fixes: part, signal: typeof signal === "string" ? signal : off ? "off" : "ok" });
    offline = false;
    if (r.ok) {
      waiting = waiting.slice(part.length);
      store.set("wait", waiting);
      metres = r.distance_m;
      // The app on this phone has taken over. The link stays good for it.
      if (r.in_app) { finish(false, true); }
    } else if (r.other) {
      trip = { ...trip, mine: false, quiet: false, status: "riding" };
      navigator.geolocation.clearWatch(watch);
      page = "ready"; why = "other";
    }
  } catch { offline = true; }
  sending = false;
  draw();
  if (waiting.length >= 400 && !offline) setTimeout(send, 300);
}

async function stayAwake() {
  try { if (!lock || lock.released) lock = await navigator.wakeLock?.request("screen"); } catch { /* the page says to keep the screen on */ }
}

document.addEventListener("visibilitychange", () => {
  if (page !== "riding") return;
  if (document.visibilityState === "hidden") {
    store.set("wait", waiting);
    ask("/fixes", { fixes: [], signal: "closed" }, { keepalive: true }).catch(() => {});
  } else {
    stayAwake();
    follow();
    send();
  }
});
addEventListener("online", () => send());
id("start").addEventListener("click", start);
id("end").addEventListener("click", async () => {
  if (!confirm(say("sure"))) return;
  busy = true;
  draw();
  try {
    // The last bit of the way first.
    for (let i = 0; waiting.length && i < 60; i++) { const n = waiting.length; await send(); if (waiting.length >= n) break; }
    const r = await ask("/end", {});
    if (r.ok) { stop(); trip = r; page = "ready"; why = ""; }
  } catch { offline = true; }
  busy = false;
  draw();
});
id("petrol").addEventListener("click", () => { id("pay").hidden = !id("pay").hidden; said = ""; draw(); if (!id("pay").hidden) id("amount").focus(); });
let tap = makeKey();
for (const x of ["amount", "litres"]) id(x).addEventListener("input", () => { if (said) { said = ""; draw(); } });
id("save").addEventListener("click", async () => {
  if (!(Number(id("amount").value) > 0)) { said = "bad"; return draw(); }
  id("save").disabled = true;
  try {
    const r = await ask("/fuel", { amount: id("amount").value, litres: id("litres").value, id: tap });
    if (r.ok) { trip = r; said = "saved"; tap = makeKey(); id("amount").value = id("litres").value = ""; id("pay").hidden = true; } else said = r.litres ? "more" : r.status === 400 || r.status === 422 ? "bad" : "net";
  } catch { said = "net"; }
  id("save").disabled = false;
  draw();
});
id("again").addEventListener("click", async () => {
  try { await where(); off = null; follow(); send(); } catch (e) { off = e?.code === 1 ? "denied" : "off"; navigator.vibrate?.(200); }
  draw();
});
id("lang").addEventListener("change", (e) => { lang = e.target.value; draw(); });

async function look() {
  try {
    const r = await ask("");
    if (page === "over") return;
    if (!r.ok) throw new Error();
    trip = r;
    if (r.status === "riding" && r.mine) return ride();
    page = "ready";
    if (r.status === "riding" && !r.quiet) why = "other";
    if (r.status === "waiting" && r.busy) why = "busy";
  } catch {
    trip ||= { owner: null, vehicle: null, status: "waiting" };
    if (!page) page = "ready";
    why = "net";
  }
  draw();
}

if (/^[A-Za-z0-9_-]{22}$/.test(token)) {
  look();
  setInterval(() => { if (page === "riding" && document.visibilityState === "visible") send(); }, 10000);
  setInterval(() => { if (page === "riding") draw(); }, 1000);
} else { page = "over"; draw(); }
addEventListener("hashchange", () => location.reload());
