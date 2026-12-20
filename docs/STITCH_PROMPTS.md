# Google Stitch साठी डिझाइन प्रॉम्प्ट्स

[Google Stitch उघडा](https://stitch.google.com/) आणि नवीन मोबाइल डिझाइन सुरू करा. [DESIGN.md](../DESIGN.md) मधले रंग, फॉन्ट आणि स्क्रीनचे नियम वापरा. फाइल जोडता येत नसल्यास पहिला प्रॉम्प्ट स्वतःच पुरेसा आहे.

**आधी फक्त प्रॉम्प्ट १ द्या.** तीन स्क्रीन पाहून अक्षरांचा आकार, बटणांची जागा आणि रंग ठरवा. पुढचे प्रॉम्प्ट त्याच प्रोजेक्टमध्ये एकेक करून द्या. इंग्रजीत सूचना दिल्या आहेत, अ‍ॅपमधला मुख्य मजकूर मराठीत हवा आहे. बाइकचे नाव आणि सर्व आकडे केवळ उदाहरणे आहेत. खरे फोटो, नंबर, ठिकाणे किंवा कागदपत्रे अपलोड करू नका.

## १. पहिल्या तीन स्क्रीन

```text
Create a private Android mobile design exploration called “माझी बाईक” for one Marathi-speaking motorcycle owner in Maharashtra. Design only, using fictional data. No code, connected accounts or publishing. If DESIGN.md is attached, use it for all frames.

Start with ONLY three separate 390 × 844 frames. They are three moments in one product. Keep the same navigation, spacing and type hierarchy. Show a stopped commuter's most likely next action within thumb reach.

Use a premium white and cool off-white interface, deep ink #132237, cobalt #1748C9, Noto Sans Devanagari, tabular Western numerals and clean outline icons. Use 16 dp margins, readable 16 sp body text, 48 dp minimum touch targets and a 56 dp main button. Keep the bike name and bell in a compact top bar. Use the tabs आज, नोंदी, खर्च, अहवाल, अधिक. Avoid stock photos, ornamental speedometers, marketing copy, neon and a grid of tiny tiles.

S03 • आज, ready to ride. Show “माझी बाईक 01”, verified meter 1,350.0 km with time, “फेरी सुरू करा” as the main camera action and “पेट्रोल भरा” beside or below it. Show today's closed km, a slim tank bar labelled “अंदाजे 11.0 / 12.0 L”, measured 50.0 km/L and one upcoming service. Keep the primary action and petrol visible without scrolling. The numbers are demonstration data.

S07 • फेरी सुरू आहे. Show opening 1,350.0 km, the start time and origin, “फेरी बंद करा”, “थांबा जोडा” and “पेट्रोल भरा”. If no later reading exists, say “पुढचं रीडिंग बाकी”. Keep unverified progress separate from completed km.

S09 • मागची फेरी बंद करायची राहिली. The rider confirms a new opening on 1 January at 1,350.0 km. Show 31 December opening 1,314.0 km, automatic close 1,350.0 km, 36.0 km credited to 31 December, then 1 January opening at the same 1,350.0 km. Use “मागची बंद करून नवी सुरू करा” as the primary action, “मागचं रीडिंग दुरुस्त करा” and “तीच फेरी चालू आहे” as alternatives. Do not invent an end time. A single confirmation saves both sides.

Return only the three named frames with natural Marathi copy. Stop for a design choice before expanding the flow.
```

**निवड करताना** तिन्ही स्क्रीनवर एकाच हाताने योग्य बटण लगेच दिसतं का ते पाहा. नव्या फेरीत 36 किमी पुन्हा धरले जात नाहीत हे स्क्रीनवरून समजलं पाहिजे.

## २. बाईक जोडणे आणि मीटर वाचणे

```text
Continue the selected design and keep S03, S07 and S09 unchanged. Reuse their components. Create the following separate Marathi frames in this project. Use the screen IDs as canvas names, outside the phone UI.

S01 Garage. Empty “पहिली बाईक जोडा” and populated variants. Switch between two bikes with separate readings, photos and open-ride badges. Offer Edit and Archive with history retained.
S02 Add or edit bike. Required nickname, optional registration pending, make, model, delivery date, tank capacity in litres, opening total odometer or camera, optional known petrol and expected average. Support “माहित नाही”. Make the first confirmed reading reusable for the first ride.
S04 Meter capture. Wide crop frame around total ODO, torch, shutter, gallery, quick retake and numeric fallback. Distinguish ODO, TRIP A, time and speed. Design a parked-use screen.
S05 Verify scan. Source crop, editable 1,350.0 km, last verified 1,314.0 km, difference 36.0 km and clear confirm. Include variants for glare, decimal ambiguity, trip meter, a lower reading blocked with a correction path, denied camera permission and unavailable cloud scan.

Show Marathi status text for reading a photo, local save and sync pending. A failed scan must keep the photo and typed data. The rider must confirm before writing a reading.
```

## ३. फेरी, ठिकाणे आणि दुरुस्ती

```text
Extend the chosen Marathi Android frames. Connect the existing S03, S04, S05, S07 and S09 to these new frames.

S06 Confirm opening. Reuse the verified meter, show local time, optional origin from current location, saved place, text or microphone, and “फेरी सुरू करा”. If yesterday is still open, show S09 instead of two consecutive confirmation steps.
S24 Add stop. A clipped route timeline with start, named intermediate stops and destination, manual place or optional GPS pin, microphone transcript preview and edit. Use fictional “घर”, “पंप”, “ऑफिस”. Offer route recording only as an explicit opt-in with a visible stop control.
S08 Confirm closing. Opening 1,350.0 km, verified closing 1,364.0 km, distance 14.0 km, destination, note and “फेरी बंद करा”. Return to Home ready for another ride. No shift or day-lock.
S10 Log. Group by date. On 1 January show 14 km plus 12 km equals 26 km. Show open, automatic close, correction and unassigned gap as distinct states. Make filtering by bike and date obvious.
S11 Detail and correction. Place and photo timeline, original values, correction reason, proposed effects on both linked readings and reports, cancel and confirm. Distinguish a genuinely overnight ride from a forgotten close.

Show a same-day second start offering to continue or close the active ride. Use one primary action and preserve the draft when back is pressed.
```

## ४. पेट्रोल, खर्च आणि सरासरी

```text
Continue the approved visual language. Design a fast pump stop, reachable from both Home and an active ride. Keep the rider in the same ride when finished.

S12 Petrol evidence. Separate thumbnails for मीटर, पंप and पावती. Show capture, gallery, retake and remove. Meter and pump guide the normal flow. Receipt is optional. Permit manual data and a saved draft. Distinguish the bike odometer from the petrol dispenser.
S13 Verify fuel. Show editable litres 2.50 L and price ₹105.40/L. Keep calculated ₹263.50 prominent. Include odometer, optional pump name with suggestions, date, payment note and “टाकी पूर्ण भरली का?” defaulting to no. When receipt and pump disagree, show both sources and let the rider choose before saving.
S14 खर्च. Petrol and maintenance sections, selected month, per-bike spend and a fuel history. Show one completed full-to-full cycle from 1,000 to 1,300 km using 2.50 L plus 3.50 L, yielding 50.0 km/L. Show separate variants for insufficient history, owner-estimated mileage and measured mileage. Show “अंदाजे 11.0 L” at 1,350 km for a 12 L full fill at 1,300 km.

Include a calm warning for an impossible quantity and a correction for a missing fill. An estimated tank is never presented as a live sensor reading. Unknown is different from empty.
```

## ५. पार्ट्स, गॅरेज आणि सर्व्हिस

```text
Design three Marathi frames for a single rider using the same system. Link them from खर्च and अधिक.

S15 Record work. Support one replaced part or a full service. Date, optional meter, garage search or create, part name, unit, quantity, rate, part subtotal, labour, discount, total, bill photo or PDF, warranty date or km, voice note. Show 2 × ₹150 plus ₹100 labour less ₹20 equals ₹380. “सर्व्हिस पूर्ण झाली” links this job to one chosen reminder. A tyre replacement does not complete an unrelated service.
S16 Parts and vendors. Type-ahead with recent choices, create a new entry inline and review a possible duplicate. Show a part’s last fitting date, km, vendor, amount and replacement history by bike. Keep saved invoices unchanged if a vendor is renamed.
S17 Service schedule. One-off or recurring. Due date, target odometer or both, optional repeat interval, reminder lead days and km. Highlight the first condition reached. Include 40 km left, due today, overdue and completed variants. Offer the next schedule for review after completion.

Keep the quick single-part entry compact. Place less frequent fields under “आणखी माहिती”.
```

## ६. कागदपत्रे आणि रिमाइंडर्स

```text
Keep the existing app shell. Create these Marathi frames using masked fictional documents only.

S18 Document wallet. RC, PUC, insurance and custom records for the selected bike. Show document type, masked identifier, valid-until date, days remaining, expiry state and attachment availability. Provide current and previous versions.
S19 Add or renew. Front, back, gallery or PDF. Show extracted dates next to the original snippet. Separate issue, policy start and expiry. Include ambiguous dates, unreadable values, no expiry, manual correction and plate mismatch. Ask before sending a document crop to cloud AI. A scan suggests fields for confirmation. Do not display any government verification badge. Renewal keeps the old version.
S20 Reminders. Upcoming, due today, overdue and resolved sections for service and documents. Show date and km reasons, affected bike, snooze, renew and record service. Include a notification-permission-denied state with in-app reminders. The lock screen hides private identifiers.

Deep-link a service alert to its job and a PUC alert to its renewal. Resolve only the selected reminder after a confirmed save.
```

## ७. रिपोर्ट, प्रिंट, Excel आणि बॅकअप

```text
Finish the remaining frames using the same Marathi visual language.

S21 Reports. Bike picker, date or month selector and custom range. Daily ride rows show places, stops, opening, closing, distance and automatic-close markers. Monthly detail includes ride count, closed distance, open rides, unassigned distance, litres bought, petrol cost, repairs, renewals, total spend and mileage basis. Tap a figure to see its source rows. Provide empty and pending-sync states.
S22 Export preview. A readable A4 page with bike alias, period, generation time, totals, exceptions and page numbers. Separate Print / PDF and Excel actions. Offer a privacy switch for locations. Keep document photos, precise coordinates and full identifiers out of exports by default.
S23 Settings and backup. Marathi / English, light / dark / system, voice language, location controls, optional cloud AI, backup on Wi-Fi, last successful sync, pending photo count, retry and verified restore. Explain local-only and cloud-backed saves. Show a failed backup without losing the phone record.

Review all 24 frames. On a 360 dp screen and foldable inner screen show S03, S09 and S13 in light and dark. Check text scaling, keyboard overlap, cut-off Marathi marks, long vendor names and one-hand access. Keep the same layout identity.
```

## ८. स्क्रीन जोडून प्रत्यक्ष वापराचा सराव

```text
Turn the existing frames into a clickable private design prototype with consistently named screens. Use only sample data. Preserve the chosen design. Add missing states as variants, never as duplicate navigation destinations.

Connect these complete journeys, including Back, Cancel, Retry and success:
1. Garage, add a bike, Home, photograph and verify, start, add a stop, close, start again the same day.
2. Missed closing, next-day opening, review one shared reading, previous day history with automatic badge, current ride open. Include a separate overnight continuation.
3. Active ride, add petrol, meter and pump images, optional receipt, edit a wrong decimal, save and return to that active ride.
4. Add a part and vendor, save the job, select those suggestions in another job. Complete a scheduled service and review the next one.
5. Scan PUC, confirm expiry, see an alert, renew and open the previous copy.
6. Monthly report, open a daily entry, correct it, preview an updated printout and spreadsheet choice.

Create a final handoff view with named frames S01 through S24, component variants, theme tokens, strings and navigation links. Keep all publishing and production integrations off. Flag anything simulated or missing.
```

## डिझाइन मंजूर करण्याआधी

- [ ] मोठे फोटो किंवा सजावट बाजूला ठेवून रीडिंग आणि मुख्य कृती पहिल्या स्क्रीनवर वाचता येतात.
- [ ] कालची फेरी, खरा रात्रीचा प्रवास आणि त्याच दिवसातली नवी फेरी यात फरक स्पष्ट आहे.
- [ ] पंपावर पावती नसली, नेटवर्क गेलं किंवा फोटो चुकला तरी नोंद पूर्ण करता येते.
- [ ] अंदाजे पेट्रोल, स्वतः दिलेलं मायलेज आणि मोजलेली सरासरी वेगळी दिसतात.
- [ ] जुनी कागदपत्रे, पार्ट्सचा इतिहास, रिपोर्ट आणि बॅकअप एका हाताने शोधता येतात.
- [ ] निवडलेल्या स्क्रीन आणि बदलांची यादी जतन केली आहे. पुढे [चाचणी यादी](TEST_CASES.md) वापरून फ्लो तपासता येतो.

Google चे संदर्भ — [Stitch आणि प्रोटोटाइप](https://blog.google/innovation-and-ai/models-and-research/google-labs/stitch-ai-ui-design/), [DESIGN.md](https://blog.google/innovation-and-ai/models-and-research/google-labs/stitch-design-md/), [Antigravity कडे स्क्रीन पाठवणे](https://blog.google/innovation-and-ai/models-and-research/google-labs/stitch-updates/).
