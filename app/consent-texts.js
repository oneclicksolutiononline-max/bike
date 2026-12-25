// Written by scripts/build-consents.mjs. What people agreed to, word for word, by version and language.
export const NOW = "2";
export const TEXTS = {
 "1": {
  "en": {
   "common": {
    "data": "What is kept",
    "use": "What for",
    "who": "Who else gets it",
    "without": "Without it",
    "rights": "You can take this back at any time, as easily as you give it: Profile, My approvals. There you also see, correct and delete your data.",
    "complain": "Not satisfied? Write to us under Report a problem or at {site}. We answer within 90 days. After that you can complain to the Data Protection Board of India."
   },
   "account": {
    "title": "My records in My Bike",
    "data": "Your name, email, date of birth, mobile number and country; your vehicles, trips, petrol, bills, expenses, income, service, papers and photos; the names of the phones you use.",
    "use": "To keep the record of your vehicle for you: distances, costs, reminders, reports and a backup, on every phone where you sign in.",
    "who": "Cloudflare keeps it for us and sends our emails. Google signs you in and names places. Nobody else.",
    "without": "My Bike cannot keep an account for you."
   },
   "location": {
    "title": "My location",
    "data": "Where this phone is, with time and speed: during a trip, and while a map is open.",
    "use": "To record the route and the kilometres of a trip, to show the way and places nearby, and to remember where the vehicle stands.",
    "who": "Google Maps gets it for the map, for places nearby, for a route and to name a place. Whoever you share a trip with sees it.",
    "without": "My Bike does not open: trips, kilometres and petrol are all counted from it."
   },
   "journeys": {
    "title": "My travel history",
    "data": "Where this phone is also while My Bike is closed, and whether you are moving. The full route for 60 days, then one line for each journey.",
    "use": "To notice your journeys by itself and to ask how you went and what it cost.",
    "who": "Nobody. It is kept with your records.",
    "without": "There is no travel history. Everything else works."
   },
   "photos": {
    "title": "Camera and photos",
    "data": "The photos you take or pick: bills, papers, the vehicle, yourself or a place.",
    "use": "To keep them with your entries, and to read amounts and dates from them on this phone.",
    "who": "Cloudflare keeps them for us. Claude AI only if you allow that separately.",
    "without": "You enter everything by hand, without photos."
   },
   "voice": {
    "title": "My voice",
    "data": "What you say after you tap the microphone, as text. My Bike keeps no recording.",
    "use": "To fill in a form, to look for a place or to ask Sufi without typing.",
    "who": "The speech service of your phone, usually Google, turns it into text.",
    "without": "You type instead."
   },
   "ai": {
    "title": "Claude AI",
    "data": "A photo to be read, or your question to Sufi with the records needed to answer it.",
    "use": "To read bills and papers and to answer your questions.",
    "who": "Anthropic, whose service is Claude. Its computers can be outside India.",
    "without": "Sufi does not answer, and bills are only read on this phone."
   },
   "crash": {
    "title": "Help after a crash",
    "data": "The name, phone number and email of the people you choose, the movement of this phone during a trip, and where you are after a crash.",
    "use": "To ask whether you are fine after a hard hit, and to call and write to your people if you do not answer.",
    "who": "The people you choose get your name and the place. Tell them that you have entered them.",
    "without": "Nobody is told by itself."
   }
  },
  "hi": {
   "common": {
    "data": "क्या रखा जाता है",
    "use": "किसलिए",
    "who": "और किसे मिलता है",
    "without": "इसके बिना",
    "rights": "इसे आप कभी भी वापस ले सकते हैं, उतनी ही आसानी से जितनी से देते हैं: प्रोफ़ाइल, मेरी मंज़ूरियाँ। वहीं अपना डेटा देख, ठीक और हटा सकते हैं।",
    "complain": "संतुष्ट नहीं? \"दिक़्क़त बताएँ\" से या {site} पर हमें लिखें। हम 90 दिन के अंदर जवाब देते हैं। उसके बाद आप Data Protection Board of India में शिकायत कर सकते हैं।"
   },
   "account": {
    "title": "My Bike में मेरे रिकॉर्ड",
    "data": "आपका नाम, ई-मेल, जन्मतिथि, मोबाइल नंबर और देश; आपकी गाड़ियाँ, ट्रिप, पेट्रोल, बिल, ख़र्च, कमाई, सर्विस, काग़ज़ात और फ़ोटो; आपके इस्तेमाल के फ़ोन के नाम।",
    "use": "आपकी गाड़ी का रिकॉर्ड आपके लिए रखने को: दूरी, ख़र्च, याद दिलाना, रिपोर्ट और बैकअप, हर उस फ़ोन पर जहाँ आप साइन इन करते हैं।",
    "who": "Cloudflare इसे हमारे लिए रखता है और हमारे ई-मेल भेजता है। Google साइन इन करता है और जगहों को नाम देता है। और किसी को नहीं।",
    "without": "My Bike आपका खाता नहीं रख सकता।"
   },
   "location": {
    "title": "मेरी लोकेशन",
    "data": "यह फ़ोन कहाँ है, समय और स्पीड के साथ: ट्रिप के दौरान, और जब मैप खुला हो।",
    "use": "ट्रिप का रास्ता और किमी रिकॉर्ड करने, रास्ता और पास की जगहें दिखाने, और गाड़ी कहाँ खड़ी है यह याद रखने को।",
    "who": "मैप, पास की जगह, रास्ता और जगह के नाम के लिए यह Google Maps को जाती है। जिसके साथ आप ट्रिप शेयर करते हैं उसे दिखती है।",
    "without": "My Bike नहीं खुलता: ट्रिप, किमी और पेट्रोल सब इसी से गिने जाते हैं।"
   },
   "journeys": {
    "title": "मेरा सफ़र का इतिहास",
    "data": "My Bike बंद होने पर भी यह फ़ोन कहाँ है, और आप चल रहे हैं या नहीं। पूरा रास्ता 60 दिन, फिर हर सफ़र की एक लाइन।",
    "use": "आपके सफ़र अपने आप पहचानने, और कैसे गए व कितना लगा यह पूछने को।",
    "who": "किसी को नहीं। यह आपके रिकॉर्ड के साथ रहता है।",
    "without": "सफ़र का इतिहास नहीं होता। बाकी सब चलता है।"
   },
   "photos": {
    "title": "कैमरा और फ़ोटो",
    "data": "जो फ़ोटो आप लेते या चुनते हैं: बिल, काग़ज़ात, गाड़ी, आप ख़ुद या जगह।",
    "use": "उन्हें आपकी एंट्री के साथ रखने, और उनमें से रक़म व तारीख़ इसी फ़ोन पर पढ़ने को।",
    "who": "Cloudflare उन्हें हमारे लिए रखता है। Claude AI को सिर्फ़ तब जब आप अलग से इजाज़त दें।",
    "without": "आप सब कुछ हाथ से भरते हैं, बिना फ़ोटो के।"
   },
   "voice": {
    "title": "मेरी आवाज़",
    "data": "माइक दबाने के बाद आप जो बोलते हैं, लिखे रूप में। My Bike रिकॉर्डिंग नहीं रखता।",
    "use": "बिना लिखे फ़ॉर्म भरने, जगह खोजने या सूफ़ी से पूछने को।",
    "who": "आपके फ़ोन की आवाज़ पहचानने वाली सेवा, आम तौर पर Google, उसे लिखे में बदलती है।",
    "without": "आप लिखते हैं।"
   },
   "ai": {
    "title": "Claude AI",
    "data": "पढ़ने वाली फ़ोटो, या सूफ़ी से आपका सवाल और जवाब के लिए ज़रूरी रिकॉर्ड।",
    "use": "बिल और काग़ज़ात पढ़ने और आपके सवालों के जवाब देने को।",
    "who": "Anthropic, जिसकी सेवा Claude है। उसके कंप्यूटर भारत के बाहर हो सकते हैं।",
    "without": "सूफ़ी जवाब नहीं देता, और बिल सिर्फ़ इसी फ़ोन पर पढ़े जाते हैं।"
   },
   "crash": {
    "title": "एक्सीडेंट के बाद मदद",
    "data": "आपके चुने लोगों का नाम, फ़ोन नंबर और ई-मेल, ट्रिप में इस फ़ोन की हलचल, और एक्सीडेंट के बाद आप कहाँ हैं।",
    "use": "ज़ोर का झटका लगने पर पूछने को कि आप ठीक हैं या नहीं, और जवाब न मिले तो आपके लोगों को कॉल करने और बताने को।",
    "who": "आपके चुने लोगों को आपका नाम और जगह मिलती है। उन्हें बताएँ कि आपने उन्हें जोड़ा है।",
    "without": "अपने आप किसी को नहीं बताया जाता।"
   }
  },
  "mr": {
   "common": {
    "data": "काय ठेवले जाते",
    "use": "कशासाठी",
    "who": "अजून कोणाला मिळते",
    "without": "याशिवाय",
    "rights": "हे तुम्ही कधीही परत घेऊ शकता, देता तितक्याच सहज: प्रोफाइल, माझ्या मंजुऱ्या. तिथेच तुमचा डेटा बघता, बदलता आणि काढता येतो.",
    "complain": "समाधान झाले नाही? \"अडचण कळवा\" मधून किंवा {site} वर आम्हाला लिहा. आम्ही 90 दिवसांत उत्तर देतो. त्यानंतर तुम्ही Data Protection Board of India कडे तक्रार करू शकता."
   },
   "account": {
    "title": "My Bike मधल्या माझ्या नोंदी",
    "data": "तुमचे नाव, ई-मेल, जन्मतारीख, मोबाईल नंबर आणि देश; तुमच्या गाड्या, ट्रिप, पेट्रोल, बिले, खर्च, कमाई, सर्व्हिस, कागदपत्रे आणि फोटो; तुम्ही वापरता त्या फोनची नावे.",
    "use": "तुमच्या गाडीची नोंद तुमच्यासाठी ठेवायला: अंतर, खर्च, आठवणी, रिपोर्ट आणि बॅकअप, तुम्ही साइन इन करता त्या प्रत्येक फोनवर.",
    "who": "Cloudflare ते आमच्यासाठी ठेवते आणि आमचे ई-मेल पाठवते. Google साइन इन करते आणि जागांना नाव देते. बाकी कोणालाही नाही.",
    "without": "My Bike तुमचे खाते ठेवू शकत नाही."
   },
   "location": {
    "title": "माझे लोकेशन",
    "data": "हा फोन कुठे आहे, वेळ आणि वेगासह: ट्रिप चालू असताना, आणि मॅप उघडा असताना.",
    "use": "ट्रिपचा रस्ता आणि किमी नोंदवायला, रस्ता आणि जवळच्या जागा दाखवायला, आणि गाडी कुठे उभी आहे ते लक्षात ठेवायला.",
    "who": "मॅप, जवळच्या जागा, रस्ता आणि जागेचे नाव यासाठी ते Google Maps ला जाते. ज्याच्यासोबत तुम्ही ट्रिप शेअर करता त्याला दिसते.",
    "without": "My Bike उघडत नाही: ट्रिप, किमी आणि पेट्रोल सगळे यावरूनच मोजले जाते."
   },
   "journeys": {
    "title": "माझा प्रवास इतिहास",
    "data": "My Bike बंद असतानाही हा फोन कुठे आहे, आणि तुम्ही फिरत आहात का. पूर्ण रस्ता 60 दिवस, मग प्रत्येक प्रवासाची एक ओळ.",
    "use": "तुमचे प्रवास आपोआप ओळखायला, आणि कसे गेलात व किती खर्च झाला ते विचारायला.",
    "who": "कोणालाही नाही. ते तुमच्या नोंदींसोबत राहते.",
    "without": "प्रवास इतिहास नसतो. बाकी सगळे चालते."
   },
   "photos": {
    "title": "कॅमेरा आणि फोटो",
    "data": "तुम्ही काढता किंवा निवडता ते फोटो: बिले, कागदपत्रे, गाडी, तुम्ही स्वतः किंवा जागा.",
    "use": "ते तुमच्या नोंदींसोबत ठेवायला, आणि त्यातली रक्कम व तारीख याच फोनवर वाचायला.",
    "who": "Cloudflare ते आमच्यासाठी ठेवते. Claude AI ला फक्त तुम्ही वेगळी परवानगी दिली तरच.",
    "without": "तुम्ही सगळे हाताने भरता, फोटोंशिवाय."
   },
   "voice": {
    "title": "माझा आवाज",
    "data": "माईक दाबल्यावर तुम्ही जे बोलता ते, मजकूर म्हणून. My Bike रेकॉर्डिंग ठेवत नाही.",
    "use": "न लिहिता फॉर्म भरायला, जागा शोधायला किंवा सूफीला विचारायला.",
    "who": "तुमच्या फोनची आवाज ओळखणारी सेवा, बहुतेक Google, त्याचा मजकूर करते.",
    "without": "तुम्ही लिहिता."
   },
   "ai": {
    "title": "Claude AI",
    "data": "वाचायचा फोटो, किंवा सूफीला विचारलेला प्रश्न आणि उत्तरासाठी लागणाऱ्या नोंदी.",
    "use": "बिले आणि कागदपत्रे वाचायला आणि तुमच्या प्रश्नांना उत्तर द्यायला.",
    "who": "Anthropic, ज्यांची Claude ही सेवा आहे. त्यांचे संगणक भारताबाहेर असू शकतात.",
    "without": "सूफी उत्तर देत नाही, आणि बिले फक्त याच फोनवर वाचली जातात."
   },
   "crash": {
    "title": "अपघातानंतर मदत",
    "data": "तुम्ही निवडलेल्या लोकांचे नाव, फोन नंबर आणि ई-मेल, ट्रिपमध्ये या फोनची हालचाल, आणि अपघातानंतर तुम्ही कुठे आहात.",
    "use": "जोराचा धक्का बसल्यावर तुम्ही ठीक आहात का ते विचारायला, आणि उत्तर नाही आले तर तुमच्या लोकांना कॉल करायला आणि कळवायला.",
    "who": "तुम्ही निवडलेल्या लोकांना तुमचे नाव आणि जागा मिळते. तुम्ही त्यांना नोंदवले आहे हे त्यांना सांगा.",
    "without": "आपोआप कोणालाही कळवले जात नाही."
   }
  },
  "ur": {
   "common": {
    "data": "کیا رکھا جاتا ہے",
    "use": "کس لیے",
    "who": "اور کسے ملتا ہے",
    "without": "اس کے بغیر",
    "rights": "اسے آپ کبھی بھی واپس لے سکتے ہیں، اتنی ہی آسانی سے جتنی سے دیتے ہیں: پروفائل، میری منظوریاں۔ وہیں اپنا ڈیٹا دیکھ، ٹھیک اور ہٹا سکتے ہیں۔",
    "complain": "مطمئن نہیں؟ \"مسئلہ بتائیں\" سے یا {site} پر ہمیں لکھیں۔ ہم 90 دن کے اندر جواب دیتے ہیں۔ اس کے بعد آپ Data Protection Board of India میں شکایت کر سکتے ہیں۔"
   },
   "account": {
    "title": "My Bike میں میرے ریکارڈ",
    "data": "آپ کا نام، ای میل، تاریخ پیدائش، موبائل نمبر اور ملک؛ آپ کی گاڑیاں، ٹرپ، پٹرول، بل، خرچ، کمائی، سروس، کاغذات اور تصویریں؛ آپ کے استعمال کے فون کے نام۔",
    "use": "آپ کی گاڑی کا ریکارڈ آپ کے لیے رکھنے کو: فاصلہ، خرچ، یاد دہانی، رپورٹ اور بیک اپ، ہر اس فون پر جہاں آپ سائن ان کرتے ہیں۔",
    "who": "Cloudflare اسے ہمارے لیے رکھتا ہے اور ہمارے ای میل بھیجتا ہے۔ Google سائن ان کرتا ہے اور جگہوں کو نام دیتا ہے۔ اور کسی کو نہیں۔",
    "without": "My Bike آپ کا اکاؤنٹ نہیں رکھ سکتا۔"
   },
   "location": {
    "title": "میری لوکیشن",
    "data": "یہ فون کہاں ہے، وقت اور رفتار کے ساتھ: ٹرپ کے دوران، اور جب نقشہ کھلا ہو۔",
    "use": "ٹرپ کا راستہ اور کلومیٹر ریکارڈ کرنے، راستہ اور پاس کی جگہیں دکھانے، اور گاڑی کہاں کھڑی ہے یہ یاد رکھنے کو۔",
    "who": "نقشے، پاس کی جگہ، راستے اور جگہ کے نام کے لیے یہ Google Maps کو جاتی ہے۔ جس کے ساتھ آپ ٹرپ شیئر کرتے ہیں اسے دکھتی ہے۔",
    "without": "My Bike نہیں کھلتا: ٹرپ، کلومیٹر اور پیٹرول سب اسی سے گنے جاتے ہیں۔"
   },
   "journeys": {
    "title": "میری سفر کی تاریخ",
    "data": "My Bike بند ہونے پر بھی یہ فون کہاں ہے، اور آپ چل رہے ہیں یا نہیں۔ پورا راستہ 60 دن، پھر ہر سفر کی ایک لائن۔",
    "use": "آپ کے سفر خود پہچاننے، اور کیسے گئے اور کتنا لگا یہ پوچھنے کو۔",
    "who": "کسی کو نہیں۔ یہ آپ کے ریکارڈ کے ساتھ رہتا ہے۔",
    "without": "سفر کی تاریخ نہیں ہوتی۔ باقی سب چلتا ہے۔"
   },
   "photos": {
    "title": "کیمرا اور تصویریں",
    "data": "جو تصویریں آپ لیتے یا چنتے ہیں: بل، کاغذات، گاڑی، آپ خود یا جگہ۔",
    "use": "انہیں آپ کے اندراج کے ساتھ رکھنے، اور ان میں سے رقم اور تاریخ اسی فون پر پڑھنے کو۔",
    "who": "Cloudflare انہیں ہمارے لیے رکھتا ہے۔ Claude AI کو صرف تب جب آپ الگ سے اجازت دیں۔",
    "without": "آپ سب کچھ ہاتھ سے بھرتے ہیں، بغیر تصویر کے۔"
   },
   "voice": {
    "title": "میری آواز",
    "data": "مائیک دبانے کے بعد آپ جو بولتے ہیں، لکھی شکل میں۔ My Bike ریکارڈنگ نہیں رکھتا۔",
    "use": "بغیر لکھے فارم بھرنے، جگہ تلاش کرنے یا صوفی سے پوچھنے کو۔",
    "who": "آپ کے فون کی آواز پہچاننے والی سروس، عام طور پر Google، اسے لکھے میں بدلتی ہے۔",
    "without": "آپ لکھتے ہیں۔"
   },
   "ai": {
    "title": "Claude AI",
    "data": "پڑھنے والی تصویر، یا صوفی سے آپ کا سوال اور جواب کے لیے ضروری ریکارڈ۔",
    "use": "بل اور کاغذات پڑھنے اور آپ کے سوالوں کے جواب دینے کو۔",
    "who": "Anthropic، جس کی سروس Claude ہے۔ اس کے کمپیوٹر بھارت سے باہر ہو سکتے ہیں۔",
    "without": "صوفی جواب نہیں دیتا، اور بل صرف اسی فون پر پڑھے جاتے ہیں۔"
   },
   "crash": {
    "title": "حادثے کے بعد مدد",
    "data": "آپ کے چنے لوگوں کا نام، فون نمبر اور ای میل، ٹرپ میں اس فون کی حرکت، اور حادثے کے بعد آپ کہاں ہیں۔",
    "use": "زور کا جھٹکا لگنے پر پوچھنے کو کہ آپ ٹھیک ہیں یا نہیں، اور جواب نہ ملے تو آپ کے لوگوں کو کال کرنے اور بتانے کو۔",
    "who": "آپ کے چنے لوگوں کو آپ کا نام اور جگہ ملتی ہے۔ انہیں بتائیں کہ آپ نے انہیں شامل کیا ہے۔",
    "without": "خود بخود کسی کو نہیں بتایا جاتا۔"
   }
  }
 },
 "2": {
  "en": {
   "common": {
    "data": "What is kept",
    "use": "What for",
    "who": "Who else gets it",
    "without": "Without it",
    "rights": "You can take this back at any time, as easily as you give it: Profile, My approvals. There you also see, correct and delete your data.",
    "complain": "Not satisfied? Write to us under Report a problem or at {site}. We answer within 90 days. After that you can complain to the Data Protection Board of India."
   },
   "account": {
    "title": "My records in My Bike",
    "data": "Your name, email, date of birth, mobile number and country; your vehicles, trips, petrol, bills, expenses, income, service, papers and photos; the names of the phones you use.",
    "use": "To keep the record of your vehicle for you: distances, costs, reminders, reports and a backup, on every phone where you sign in.",
    "who": "Cloudflare keeps it for us. Cloudflare or Resend sends our emails. Google signs you in and names places. Nobody else.",
    "without": "My Bike cannot keep an account for you."
   },
   "location": {
    "title": "My location",
    "data": "Where this phone is, with time and speed: during a trip, and while a map is open.",
    "use": "To record the route and the kilometres of a trip, to show the way and places nearby, and to remember where the vehicle stands.",
    "who": "Google Maps gets it for the map, for places nearby, for a route and to name a place. Whoever you share a trip with sees it.",
    "without": "My Bike does not open: trips, kilometres and petrol are all counted from it."
   },
   "journeys": {
    "title": "My travel history",
    "data": "Where this phone is also while My Bike is closed, and whether you are moving. The full route for 60 days, then one line for each journey.",
    "use": "To notice your journeys by itself and to ask how you went and what it cost.",
    "who": "Nobody. It is kept with your records.",
    "without": "There is no travel history. Everything else works."
   },
   "photos": {
    "title": "Camera and photos",
    "data": "The photos you take or pick: bills, papers, the vehicle, yourself or a place.",
    "use": "To keep them with your entries, and to read amounts and dates from them on this phone.",
    "who": "Cloudflare keeps them for us. Claude AI only if you allow that separately.",
    "without": "You enter everything by hand, without photos."
   },
   "voice": {
    "title": "My voice",
    "data": "What you say after you tap the microphone, as text. My Bike keeps no recording.",
    "use": "To fill in a form, to look for a place or to ask Sufi without typing.",
    "who": "The speech service of your phone, usually Google, turns it into text.",
    "without": "You type instead."
   },
   "ai": {
    "title": "Claude AI",
    "data": "A photo to be read, or your question to Sufi with the records needed to answer it.",
    "use": "To read bills and papers and to answer your questions.",
    "who": "Anthropic, whose service is Claude. Its computers can be outside India.",
    "without": "Sufi does not answer, and bills are only read on this phone."
   },
   "crash": {
    "title": "Help after a crash",
    "data": "The name, phone number and email of the people you choose, the movement of this phone during a trip, and where you are after a crash.",
    "use": "To ask whether you are fine after a hard hit, and to call and write to your people if you do not answer.",
    "who": "The people you choose get your name and the place. Tell them that you have entered them.",
    "without": "Nobody is told by itself."
   }
  },
  "hi": {
   "common": {
    "data": "क्या रखा जाता है",
    "use": "किसलिए",
    "who": "और किसे मिलता है",
    "without": "इसके बिना",
    "rights": "इसे आप कभी भी वापस ले सकते हैं, उतनी ही आसानी से जितनी से देते हैं: प्रोफ़ाइल, मेरी मंज़ूरियाँ। वहीं अपना डेटा देख, ठीक और हटा सकते हैं।",
    "complain": "संतुष्ट नहीं? \"दिक़्क़त बताएँ\" से या {site} पर हमें लिखें। हम 90 दिन के अंदर जवाब देते हैं। उसके बाद आप Data Protection Board of India में शिकायत कर सकते हैं।"
   },
   "account": {
    "title": "My Bike में मेरे रिकॉर्ड",
    "data": "आपका नाम, ई-मेल, जन्मतिथि, मोबाइल नंबर और देश; आपकी गाड़ियाँ, ट्रिप, पेट्रोल, बिल, ख़र्च, कमाई, सर्विस, काग़ज़ात और फ़ोटो; आपके इस्तेमाल के फ़ोन के नाम।",
    "use": "आपकी गाड़ी का रिकॉर्ड आपके लिए रखने को: दूरी, ख़र्च, याद दिलाना, रिपोर्ट और बैकअप, हर उस फ़ोन पर जहाँ आप साइन इन करते हैं।",
    "who": "Cloudflare इसे हमारे लिए रखता है। हमारे ई-मेल Cloudflare या Resend भेजता है। Google साइन इन करता है और जगहों को नाम देता है। और किसी को नहीं।",
    "without": "My Bike आपका खाता नहीं रख सकता।"
   },
   "location": {
    "title": "मेरी लोकेशन",
    "data": "यह फ़ोन कहाँ है, समय और स्पीड के साथ: ट्रिप के दौरान, और जब मैप खुला हो।",
    "use": "ट्रिप का रास्ता और किमी रिकॉर्ड करने, रास्ता और पास की जगहें दिखाने, और गाड़ी कहाँ खड़ी है यह याद रखने को।",
    "who": "मैप, पास की जगह, रास्ता और जगह के नाम के लिए यह Google Maps को जाती है। जिसके साथ आप ट्रिप शेयर करते हैं उसे दिखती है।",
    "without": "My Bike नहीं खुलता: ट्रिप, किमी और पेट्रोल सब इसी से गिने जाते हैं।"
   },
   "journeys": {
    "title": "मेरा सफ़र का इतिहास",
    "data": "My Bike बंद होने पर भी यह फ़ोन कहाँ है, और आप चल रहे हैं या नहीं। पूरा रास्ता 60 दिन, फिर हर सफ़र की एक लाइन।",
    "use": "आपके सफ़र अपने आप पहचानने, और कैसे गए व कितना लगा यह पूछने को।",
    "who": "किसी को नहीं। यह आपके रिकॉर्ड के साथ रहता है।",
    "without": "सफ़र का इतिहास नहीं होता। बाकी सब चलता है।"
   },
   "photos": {
    "title": "कैमरा और फ़ोटो",
    "data": "जो फ़ोटो आप लेते या चुनते हैं: बिल, काग़ज़ात, गाड़ी, आप ख़ुद या जगह।",
    "use": "उन्हें आपकी एंट्री के साथ रखने, और उनमें से रक़म व तारीख़ इसी फ़ोन पर पढ़ने को।",
    "who": "Cloudflare उन्हें हमारे लिए रखता है। Claude AI को सिर्फ़ तब जब आप अलग से इजाज़त दें।",
    "without": "आप सब कुछ हाथ से भरते हैं, बिना फ़ोटो के।"
   },
   "voice": {
    "title": "मेरी आवाज़",
    "data": "माइक दबाने के बाद आप जो बोलते हैं, लिखे रूप में। My Bike रिकॉर्डिंग नहीं रखता।",
    "use": "बिना लिखे फ़ॉर्म भरने, जगह खोजने या सूफ़ी से पूछने को।",
    "who": "आपके फ़ोन की आवाज़ पहचानने वाली सेवा, आम तौर पर Google, उसे लिखे में बदलती है।",
    "without": "आप लिखते हैं।"
   },
   "ai": {
    "title": "Claude AI",
    "data": "पढ़ने वाली फ़ोटो, या सूफ़ी से आपका सवाल और जवाब के लिए ज़रूरी रिकॉर्ड।",
    "use": "बिल और काग़ज़ात पढ़ने और आपके सवालों के जवाब देने को।",
    "who": "Anthropic, जिसकी सेवा Claude है। उसके कंप्यूटर भारत के बाहर हो सकते हैं।",
    "without": "सूफ़ी जवाब नहीं देता, और बिल सिर्फ़ इसी फ़ोन पर पढ़े जाते हैं।"
   },
   "crash": {
    "title": "एक्सीडेंट के बाद मदद",
    "data": "आपके चुने लोगों का नाम, फ़ोन नंबर और ई-मेल, ट्रिप में इस फ़ोन की हलचल, और एक्सीडेंट के बाद आप कहाँ हैं।",
    "use": "ज़ोर का झटका लगने पर पूछने को कि आप ठीक हैं या नहीं, और जवाब न मिले तो आपके लोगों को कॉल करने और बताने को।",
    "who": "आपके चुने लोगों को आपका नाम और जगह मिलती है। उन्हें बताएँ कि आपने उन्हें जोड़ा है।",
    "without": "अपने आप किसी को नहीं बताया जाता।"
   }
  },
  "mr": {
   "common": {
    "data": "काय ठेवले जाते",
    "use": "कशासाठी",
    "who": "अजून कोणाला मिळते",
    "without": "याशिवाय",
    "rights": "हे तुम्ही कधीही परत घेऊ शकता, देता तितक्याच सहज: प्रोफाइल, माझ्या मंजुऱ्या. तिथेच तुमचा डेटा बघता, बदलता आणि काढता येतो.",
    "complain": "समाधान झाले नाही? \"अडचण कळवा\" मधून किंवा {site} वर आम्हाला लिहा. आम्ही 90 दिवसांत उत्तर देतो. त्यानंतर तुम्ही Data Protection Board of India कडे तक्रार करू शकता."
   },
   "account": {
    "title": "My Bike मधल्या माझ्या नोंदी",
    "data": "तुमचे नाव, ई-मेल, जन्मतारीख, मोबाईल नंबर आणि देश; तुमच्या गाड्या, ट्रिप, पेट्रोल, बिले, खर्च, कमाई, सर्व्हिस, कागदपत्रे आणि फोटो; तुम्ही वापरता त्या फोनची नावे.",
    "use": "तुमच्या गाडीची नोंद तुमच्यासाठी ठेवायला: अंतर, खर्च, आठवणी, रिपोर्ट आणि बॅकअप, तुम्ही साइन इन करता त्या प्रत्येक फोनवर.",
    "who": "Cloudflare ते आमच्यासाठी ठेवते. आमचे ई-मेल Cloudflare किंवा Resend पाठवते. Google साइन इन करते आणि जागांना नाव देते. बाकी कोणालाही नाही.",
    "without": "My Bike तुमचे खाते ठेवू शकत नाही."
   },
   "location": {
    "title": "माझे लोकेशन",
    "data": "हा फोन कुठे आहे, वेळ आणि वेगासह: ट्रिप चालू असताना, आणि मॅप उघडा असताना.",
    "use": "ट्रिपचा रस्ता आणि किमी नोंदवायला, रस्ता आणि जवळच्या जागा दाखवायला, आणि गाडी कुठे उभी आहे ते लक्षात ठेवायला.",
    "who": "मॅप, जवळच्या जागा, रस्ता आणि जागेचे नाव यासाठी ते Google Maps ला जाते. ज्याच्यासोबत तुम्ही ट्रिप शेअर करता त्याला दिसते.",
    "without": "My Bike उघडत नाही: ट्रिप, किमी आणि पेट्रोल सगळे यावरूनच मोजले जाते."
   },
   "journeys": {
    "title": "माझा प्रवास इतिहास",
    "data": "My Bike बंद असतानाही हा फोन कुठे आहे, आणि तुम्ही फिरत आहात का. पूर्ण रस्ता 60 दिवस, मग प्रत्येक प्रवासाची एक ओळ.",
    "use": "तुमचे प्रवास आपोआप ओळखायला, आणि कसे गेलात व किती खर्च झाला ते विचारायला.",
    "who": "कोणालाही नाही. ते तुमच्या नोंदींसोबत राहते.",
    "without": "प्रवास इतिहास नसतो. बाकी सगळे चालते."
   },
   "photos": {
    "title": "कॅमेरा आणि फोटो",
    "data": "तुम्ही काढता किंवा निवडता ते फोटो: बिले, कागदपत्रे, गाडी, तुम्ही स्वतः किंवा जागा.",
    "use": "ते तुमच्या नोंदींसोबत ठेवायला, आणि त्यातली रक्कम व तारीख याच फोनवर वाचायला.",
    "who": "Cloudflare ते आमच्यासाठी ठेवते. Claude AI ला फक्त तुम्ही वेगळी परवानगी दिली तरच.",
    "without": "तुम्ही सगळे हाताने भरता, फोटोंशिवाय."
   },
   "voice": {
    "title": "माझा आवाज",
    "data": "माईक दाबल्यावर तुम्ही जे बोलता ते, मजकूर म्हणून. My Bike रेकॉर्डिंग ठेवत नाही.",
    "use": "न लिहिता फॉर्म भरायला, जागा शोधायला किंवा सूफीला विचारायला.",
    "who": "तुमच्या फोनची आवाज ओळखणारी सेवा, बहुतेक Google, त्याचा मजकूर करते.",
    "without": "तुम्ही लिहिता."
   },
   "ai": {
    "title": "Claude AI",
    "data": "वाचायचा फोटो, किंवा सूफीला विचारलेला प्रश्न आणि उत्तरासाठी लागणाऱ्या नोंदी.",
    "use": "बिले आणि कागदपत्रे वाचायला आणि तुमच्या प्रश्नांना उत्तर द्यायला.",
    "who": "Anthropic, ज्यांची Claude ही सेवा आहे. त्यांचे संगणक भारताबाहेर असू शकतात.",
    "without": "सूफी उत्तर देत नाही, आणि बिले फक्त याच फोनवर वाचली जातात."
   },
   "crash": {
    "title": "अपघातानंतर मदत",
    "data": "तुम्ही निवडलेल्या लोकांचे नाव, फोन नंबर आणि ई-मेल, ट्रिपमध्ये या फोनची हालचाल, आणि अपघातानंतर तुम्ही कुठे आहात.",
    "use": "जोराचा धक्का बसल्यावर तुम्ही ठीक आहात का ते विचारायला, आणि उत्तर नाही आले तर तुमच्या लोकांना कॉल करायला आणि कळवायला.",
    "who": "तुम्ही निवडलेल्या लोकांना तुमचे नाव आणि जागा मिळते. तुम्ही त्यांना नोंदवले आहे हे त्यांना सांगा.",
    "without": "आपोआप कोणालाही कळवले जात नाही."
   }
  },
  "ur": {
   "common": {
    "data": "کیا رکھا جاتا ہے",
    "use": "کس لیے",
    "who": "اور کسے ملتا ہے",
    "without": "اس کے بغیر",
    "rights": "اسے آپ کبھی بھی واپس لے سکتے ہیں، اتنی ہی آسانی سے جتنی سے دیتے ہیں: پروفائل، میری منظوریاں۔ وہیں اپنا ڈیٹا دیکھ، ٹھیک اور ہٹا سکتے ہیں۔",
    "complain": "مطمئن نہیں؟ \"مسئلہ بتائیں\" سے یا {site} پر ہمیں لکھیں۔ ہم 90 دن کے اندر جواب دیتے ہیں۔ اس کے بعد آپ Data Protection Board of India میں شکایت کر سکتے ہیں۔"
   },
   "account": {
    "title": "My Bike میں میرے ریکارڈ",
    "data": "آپ کا نام، ای میل، تاریخ پیدائش، موبائل نمبر اور ملک؛ آپ کی گاڑیاں، ٹرپ، پٹرول، بل، خرچ، کمائی، سروس، کاغذات اور تصویریں؛ آپ کے استعمال کے فون کے نام۔",
    "use": "آپ کی گاڑی کا ریکارڈ آپ کے لیے رکھنے کو: فاصلہ، خرچ، یاد دہانی، رپورٹ اور بیک اپ، ہر اس فون پر جہاں آپ سائن ان کرتے ہیں۔",
    "who": "Cloudflare اسے ہمارے لیے رکھتا ہے۔ ہمارے ای میل Cloudflare یا Resend بھیجتا ہے۔ Google سائن ان کرتا ہے اور جگہوں کو نام دیتا ہے۔ اور کسی کو نہیں۔",
    "without": "My Bike آپ کا اکاؤنٹ نہیں رکھ سکتا۔"
   },
   "location": {
    "title": "میری لوکیشن",
    "data": "یہ فون کہاں ہے، وقت اور رفتار کے ساتھ: ٹرپ کے دوران، اور جب نقشہ کھلا ہو۔",
    "use": "ٹرپ کا راستہ اور کلومیٹر ریکارڈ کرنے، راستہ اور پاس کی جگہیں دکھانے، اور گاڑی کہاں کھڑی ہے یہ یاد رکھنے کو۔",
    "who": "نقشے، پاس کی جگہ، راستے اور جگہ کے نام کے لیے یہ Google Maps کو جاتی ہے۔ جس کے ساتھ آپ ٹرپ شیئر کرتے ہیں اسے دکھتی ہے۔",
    "without": "My Bike نہیں کھلتا: ٹرپ، کلومیٹر اور پیٹرول سب اسی سے گنے جاتے ہیں۔"
   },
   "journeys": {
    "title": "میری سفر کی تاریخ",
    "data": "My Bike بند ہونے پر بھی یہ فون کہاں ہے، اور آپ چل رہے ہیں یا نہیں۔ پورا راستہ 60 دن، پھر ہر سفر کی ایک لائن۔",
    "use": "آپ کے سفر خود پہچاننے، اور کیسے گئے اور کتنا لگا یہ پوچھنے کو۔",
    "who": "کسی کو نہیں۔ یہ آپ کے ریکارڈ کے ساتھ رہتا ہے۔",
    "without": "سفر کی تاریخ نہیں ہوتی۔ باقی سب چلتا ہے۔"
   },
   "photos": {
    "title": "کیمرا اور تصویریں",
    "data": "جو تصویریں آپ لیتے یا چنتے ہیں: بل، کاغذات، گاڑی، آپ خود یا جگہ۔",
    "use": "انہیں آپ کے اندراج کے ساتھ رکھنے، اور ان میں سے رقم اور تاریخ اسی فون پر پڑھنے کو۔",
    "who": "Cloudflare انہیں ہمارے لیے رکھتا ہے۔ Claude AI کو صرف تب جب آپ الگ سے اجازت دیں۔",
    "without": "آپ سب کچھ ہاتھ سے بھرتے ہیں، بغیر تصویر کے۔"
   },
   "voice": {
    "title": "میری آواز",
    "data": "مائیک دبانے کے بعد آپ جو بولتے ہیں، لکھی شکل میں۔ My Bike ریکارڈنگ نہیں رکھتا۔",
    "use": "بغیر لکھے فارم بھرنے، جگہ تلاش کرنے یا صوفی سے پوچھنے کو۔",
    "who": "آپ کے فون کی آواز پہچاننے والی سروس، عام طور پر Google، اسے لکھے میں بدلتی ہے۔",
    "without": "آپ لکھتے ہیں۔"
   },
   "ai": {
    "title": "Claude AI",
    "data": "پڑھنے والی تصویر، یا صوفی سے آپ کا سوال اور جواب کے لیے ضروری ریکارڈ۔",
    "use": "بل اور کاغذات پڑھنے اور آپ کے سوالوں کے جواب دینے کو۔",
    "who": "Anthropic، جس کی سروس Claude ہے۔ اس کے کمپیوٹر بھارت سے باہر ہو سکتے ہیں۔",
    "without": "صوفی جواب نہیں دیتا، اور بل صرف اسی فون پر پڑھے جاتے ہیں۔"
   },
   "crash": {
    "title": "حادثے کے بعد مدد",
    "data": "آپ کے چنے لوگوں کا نام، فون نمبر اور ای میل، ٹرپ میں اس فون کی حرکت، اور حادثے کے بعد آپ کہاں ہیں۔",
    "use": "زور کا جھٹکا لگنے پر پوچھنے کو کہ آپ ٹھیک ہیں یا نہیں، اور جواب نہ ملے تو آپ کے لوگوں کو کال کرنے اور بتانے کو۔",
    "who": "آپ کے چنے لوگوں کو آپ کا نام اور جگہ ملتی ہے۔ انہیں بتائیں کہ آپ نے انہیں شامل کیا ہے۔",
    "without": "خود بخود کسی کو نہیں بتایا جاتا۔"
   }
  }
 }
};
