---
version: alpha
name: "Majhi Bike"
description: "Personal Android motorcycle log for a Marathi-speaking rider. Working title माझी बाईक."
colors:
  primary: "#1748C9"
  on-primary: "#FFFFFF"
  surface: "#FFFFFF"
  background: "#F5F7FA"
  on-surface: "#132237"
  secondary: "#485B70"
  primary-container: "#EAF0FF"
  outline: "#69798D"
  separator: "#DEE5ED"
  success: "#116343"
  warning: "#854500"
  error: "#AF2636"
  dark-background: "#0D1421"
  dark-surface: "#192436"
  dark-text: "#F2F6FF"
  dark-secondary: "#BAC9DD"
  dark-primary: "#A9C4FF"
  dark-on-primary: "#102454"
  dark-success: "#85E0B8"
  dark-warning: "#FFD08C"
  dark-error: "#FFB2B8"
typography:
  reading:
    fontFamily: "Inter"
    fontSize: 40px
    fontWeight: 700
    lineHeight: 1.2
  title:
    fontFamily: "Noto Sans Devanagari"
    fontSize: 24px
    fontWeight: 700
    lineHeight: 1.45
  body:
    fontFamily: "Noto Sans Devanagari"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 1.55
  action:
    fontFamily: "Noto Sans Devanagari"
    fontSize: 17px
    fontWeight: 600
    lineHeight: 1.45
  label:
    fontFamily: "Noto Sans Devanagari"
    fontSize: 14px
    fontWeight: 500
    lineHeight: 1.5
rounded:
  sm: 8px
  md: 12px
  lg: 18px
spacing:
  xs: 4px
  sm: 8px
  md: 16px
  lg: 24px
  xl: 32px
components:
  primary-action:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.action}"
    rounded: "{rounded.md}"
    height: 56px
  meter-panel:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.lg}"
    padding: "{spacing.md}"
  warning-label:
    textColor: "{colors.warning}"
    typography: "{typography.label}"
---

# माझी बाईक

## Overview

Design a personal motorcycle diary for a rider stopped at home, at work or at a petrol pump. Make it easy to see the last verified odometer, photograph the next one and save it with one hand. The first frame should answer three questions within a glance. Which bike is selected? Is a ride still open? What should I tap now?

The working title is editable. Design Android phone screens first, in Marathi with an English alternative. Use realistic fictional data for prototypes. Give the app its own identity. Keep it independent of any company or fleet software.

## Colors

Use a cool white canvas with a white meter panel, deep ink numbers and a single cobalt primary action. Keep muted text legible in sunlight. Pair each status with an icon and words. Green marks confirmed records, amber marks review or upcoming deadlines, and red marks blocked values or an overdue item. Use separators for group boundaries, with darker outlines on editable fields.

Dark mode uses the dark palette above, pale blue actions with dark ink, and lighter status colors on a dark surface. Keep the component dimensions and order unchanged. Use the same hierarchy when the phone switches themes.

## Typography

Use tabular Western numerals for readings, litres and Indian currency. Support typed Marathi numerals too. Display 1,350.0 km, 2.50 L, ₹105.40/L and 50.0 km/L with distinct units. Preserve meaningful decimal places, never truncate a digit and allow the unit to wrap separately. Use Marathi month names to disambiguate dates. Give Devanagari vowel marks room above and below the baseline. Test text at 200% size and wrap labels without obscuring values.

## Layout

Use a 390 × 844 reference canvas, 16 dp horizontal margins, 8 dp gaps within related controls and 24 dp between sections. Keep a minimum tap area of 48 × 48 dp. All fixed actions sit above the navigation and keyboard safe areas. Allow a taller action for wrapped text.

- Persistent navigation has five destinations in this order — आज, नोंदी, खर्च, अहवाल, अधिक. The active destination uses an icon and label. Give every icon an accessible name.
- The top bar holds the selected bike and a bell with the count of actionable reminders. Tapping the name opens the garage. More contains the garage, service schedule, documents, parts and vendors, settings and backup.
- Keep the primary action and Add petrol visible without scrolling on a standard phone at default text size. Single-purpose camera and review screens replace bottom navigation with a safe back action and fixed confirmation area.
- At 360 dp, stack values before shrinking text. A foldable cover uses the phone layout. On the inner display, show list and detail side by side, keep the hinge free and preserve the current draft through resizing.

## Elevation & Depth

Use restrained surface contrast, fine rules and whitespace. Keep shadows for the camera control tray, action sheets and dialogs. One elevated surface at a time. A numeric reading and a clear status carry the visual emphasis.

## Shapes

Use a rounded rectangular camera guide, subtle rounded corners on inputs and a slim horizontal fuel gauge with ticks and a text equivalent. Reserve circles for the shutter and small icon actions. Keep the odometer grouped as one number. Use simple outline icons of a motorcycle, meter, camera, fuel pump, spanner, document and bell.

## Motion & Micro-interaction

Use a short focus transition on capture and subtle confirmation feedback after a durable local save. Show an explicit busy label during scanning. Allow a rider to switch to manual entry immediately. Respect reduced motion, keep verified values stable and preserve the draft if interrupted. A double tap must result in one save.

## Voice & Content Strategy

Every message should tell the rider what was read, what will change or what to do next. Use “मीटरचा फोटो”, “पुन्हा फोटो घ्या”, “स्वतः भरा”, “फेरी सुरू करा”, “फेरी बंद करा”, “पेट्रोल भरा”, “थांबा जोडा”, “तपासून जतन करा” and “सर्व्हिस पूर्ण झाली”. Display “फोनवर जतन झाले” separately from “बॅकअप पूर्ण”. In English use Start ride, End ride and Add petrol. Use “अंदाजे” for fuel and range. Label measured mileage “दोन फुल टाक्यांमधील सरासरी”.

A new opening after a missed close should say “मागची फेरी बंद करून नवी सुरू होईल”. Show the two dates, one shared reading, distance assigned to the earlier date and an option to correct the previous close. For a genuine night ride offer “तीच फेरी चालू आहे”. Use “मागची फेरी” when several days have passed.

## Components

1. **Home** — Bike picker, recent confirmed odometer and timestamp, ride status, one primary action, Add petrol, today’s completed distance and current ride progress in separate lines. Show fuel with an as-of reading, mileage basis, next reminder and latest activity. New accounts show “बाईक जोडा”. Unknown fuel reads “अजून मोजता येत नाही” with a calibration action.
2. **Camera and OCR** — Wide crop framing ODO, flash and gallery, manual option, preview, editable number with unit, previous value and difference. Put uncertain digits next to the source crop. Include blur, glare, trip-meter mismatch, camera permission denied and offline states. Never save a scan on its own.
3. **Ride** — Date, time, place or voice, current meter, optional stops and a short note. The active state shows the opening and latest known distance. A fuel stop keeps the ride open. The overnight choice should work without knowing the exact old end time.
4. **Refuel** — Three distinct attachment slots labelled मीटर, पंप, पावती. Mark the receipt optional and allow manual recording. Review litres and unit rate. Update the rupee amount as either changes. Mark full tank only on explicit confirmation. Show conflicting values together.
5. **History** — Group entries by business date. Distinguish an auto-close, a manually corrected entry, an unrecorded gap and an open ride. Keep facts and thumbnails together. Offer a correction preview showing both linked records where applicable.
6. **Maintenance and reminders** — Searchable, reusable part and vendor names, a compact invoice with separate labour, next service date and km, expiry list and renewal history. Distinguish a due service from an expired document. Hide sensitive document numbers until opened.
7. **Reports** — Daily and monthly filters, place names with stops in order, recorded km, litres purchased, spending and mileage basis. Separate an unresolved distance gap from ridden totals. Offer Print / PDF and Excel. Include a privacy option for location.
8. **Permissions and recovery** — Request camera, microphone, notifications and location only where used. Manual input remains available. Label saved-on-phone, pending backup, synced and failed states separately. Offer retry, export and verified restore. Show what leaves the phone before any cloud scan.

## Do's and Don'ts

- Keep one visual language across all screens, including empty, error, offline and loading states.
- Use a compact bike photo only if the owner adds one. Start with a small line icon. Skip stock photography, decorative speedometers, neon glows, giant headers and promotional copy.
- Keep dates, km and litres easy to read in bright sunlight. Do not invent fuel levels, travelled locations, government status or service intervals.
- Do not add organizational roles, approvals, shifts, attendance, vendor billing workflows or continuous tracking by default.
- This file describes a proposed visual system. Generate a private prototype with synthetic data only. Do not publish, connect real accounts or request credentials.
