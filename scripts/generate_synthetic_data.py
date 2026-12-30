#!/usr/bin/env python3
"""Generate a synthetic customer-effort (CES) survey export for the demo.

Everything in this file is invented: journeys, reasons, comments, app name,
customer hashes, phone numbers and e-mails. The output has the same 12 columns
as a typical in-app survey export, so the BigQuery pipeline runs on it unchanged.

Usage:
    python3 scripts/generate_synthetic_data.py --rows 20000 --out data/synthetic_feedback.csv
"""
import argparse
import csv
import hashlib
import random
from datetime import datetime, timedelta

HEADER = ["Journey", "Record ID", "Completed", "Month", "CES Score", "In Report Period",
          "Reason (Q2)", "Other - Specify (Q3)", "Started", "Last Modified",
          "Survey Name", "Source URL"]

# journey: (journey code, screen name, share of responses, average CES)
JOURNEYS = {
    "Pay bill":             ("PAY_BILL",    "PayBillScreen",   0.22, 3.9),
    "Recharge":             ("RECHARGE",    "RechargeScreen",  0.20, 4.0),
    "Buy add-on":           ("ADDON",       "AddonCatalogue",  0.14, 3.1),
    "Login":                ("LOGIN",       "LoginScreen",     0.12, 3.0),
    "Change plan":          ("PLAN_CHANGE", "PlanDetails",     0.10, 2.8),
    "Raise a complaint":    ("COMPLAINT",   "SupportHome",     0.08, 2.4),
    "Manage home internet": ("HOME",        "HomeServices",    0.08, 2.7),
    "Activate eSIM":        ("ESIM",        "EsimActivation",  0.06, 2.9),
}

# Q2 is asked only when the score is 1 or 2
REASONS = [("Not user friendly", 28), ("Information not clear", 14), ("Too many steps", 12),
           ("Technical error", 10), ("Payment issue", 6), ("Could not find what I needed", 4),
           ("Others, Please Specify", 26)]

# Responses per month: volume falls through the year
MONTH_WEIGHTS = {1: 13.4, 2: 11.8, 3: 10.9, 4: 9.6, 5: 8.7, 6: 7.6, 7: 6.4, 8: 5.6, 9: 5.3}

# Open-text themes: English and Arabic wordings, and the journeys they usually appear in
THEMES = {
    "app_crash": (8, ["Pay bill", "Recharge", "Buy add-on", "Login"],
        ["The app keeps crashing when I open the payment page",
         "App closed by itself twice before I could finish",
         "Screen freezes after I press continue",
         "the app is very slow and hangs"],
        ["التطبيق يتوقف عند فتح صفحة الدفع", "التطبيق بطيء جدا ويعلق"]),
    "otp": (7, ["Login", "Activate eSIM"],
        ["I never received the OTP code",
         "OTP expired before it arrived",
         "Login code comes after 5 minutes",
         "cannot log in, it keeps asking for verification"],
        ["لم يصلني رمز التحقق", "لا أستطيع تسجيل الدخول"]),
    "payment_failed": (8, ["Pay bill", "Recharge", "Buy add-on"],
        ["Payment failed but money was deducted from my card",
         "Card payment declined three times",
         "Wallet payment option is not working",
         "payment gateway error every time"],
        ["فشل الدفع ولكن تم خصم المبلغ", "الدفع بالبطاقة لا يعمل"]),
    "high_bill": (7, ["Pay bill"],
        ["My bill is much higher than my plan price",
         "Charged for services I never subscribed to",
         "I don't understand the extra charges on my bill",
         "bill shows roaming charges but I did not travel"],
        ["الفاتورة أعلى من سعر الباقة", "تم احتساب رسوم لم أطلبها"]),
    "recharge_missing": (6, ["Recharge"],
        ["Recharge done but balance not updated",
         "I recharged and the credit did not show",
         "Balance still zero one hour after recharge"],
        ["تم الشحن ولكن الرصيد لم يتغير"]),
    "addon_inactive": (6, ["Buy add-on"],
        ["Bought a data add-on but it is not active",
         "Add-on purchased but I still have no data",
         "The bundle I bought disappeared"],
        ["اشتريت باقة إضافية ولم يتم تفعيلها"]),
    "plan_renewal": (6, ["Change plan"],
        ["Cannot change my plan in the app",
         "Plan changed without my consent",
         "My plan renewed automatically and I was charged",
         "Downgrade option is not available"],
        ["تم تجديد الباقة بدون موافقتي", "لا يوجد خيار لتغيير الباقة"]),
    "cancellation": (6, ["Change plan", "Manage home internet"],
        ["Very difficult to cancel my contract",
         "No option to cancel the service in the app",
         "They told me I have to visit a shop to cancel"],
        ["لا أستطيع إلغاء العقد من التطبيق"]),
    "slow_internet": (7, ["Manage home internet"],
        ["Home internet is very slow in the evening",
         "Internet disconnects every few minutes",
         "Speed is much lower than what I pay for",
         "no network coverage in my building"],
        ["الإنترنت بطيء جدا", "الانترنت ينقطع باستمرار"]),
    "support_unreachable": (9, ["Raise a complaint"],
        ["Waited 40 minutes on the call and nobody answered",
         "Chat support closes before an agent joins",
         "Impossible to reach customer care",
         "nobody replies to my emails"],
        ["لا أحد يرد على الاتصال", "لم أتمكن من التواصل مع خدمة العملاء"]),
    "complaint_open": (6, ["Raise a complaint"],
        ["I raised a complaint two weeks ago and it is still open",
         "Ticket closed without solving my issue",
         "Third time I report the same problem"],
        ["قدمت شكوى منذ أسبوعين ولم يتم حلها"]),
    "esim": (5, ["Activate eSIM"],
        ["eSIM QR code does not work",
         "eSIM activation stuck on pending",
         "Had to visit a shop to activate eSIM"],
        ["لم يتم تفعيل الشريحة الإلكترونية"]),
    "unclear_info": (5, ["Buy add-on", "Change plan"],
        ["Prices are not clear before I confirm",
         "Too many offers, I cannot compare them",
         "Terms of the add-on are hidden"],
        ["المعلومات غير واضحة"]),
    "positive": (2, [],
        ["Easy and fast, thank you", "Everything worked fine", "Good app but could be faster"],
        ["تطبيق ممتاز وسهل"]),
}

# A story for the demo: a payment gateway problem in May-June lowers effort
# scores for the payment journeys and floods the comments with failed payments
INCIDENT_MONTHS = {5, 6}
INCIDENT_JOURNEYS = {"Pay bill", "Recharge", "Buy add-on"}

# Invented contact details, so the masking step has something to mask
FAKE_PII = [" call me on 050 000 0000", " my number is +971 55 000 0000",
            " my email is customer@example.com", " account 1234567890 please check"]


def pick(weighted):
    items, weights = zip(*weighted)
    return random.choices(items, weights=weights)[0]


def comment_for(journey, incident=False):
    themes = [(k, v[0] * (4 if journey in v[1] else 1)) for k, v in THEMES.items()]
    if incident:
        themes = [(k, w * 6 if k == "payment_failed" else w) for k, w in themes]
    chosen = [pick(themes)]
    if random.random() < 0.15:                        # some comments mention two problems
        chosen.append(pick(themes))
    roll = random.random()
    parts = []
    for theme in dict.fromkeys(chosen):
        _, _, english, arabic = THEMES[theme]
        parts.append(random.choice(arabic) if roll < 0.12 else random.choice(english))
    text = ". ".join(parts)
    if 0.12 <= roll < 0.15:                           # mixed English and Arabic
        text += " " + random.choice(["الرجاء المساعدة", "شكرا"])
    if random.random() < 0.02:
        text += random.choice(FAKE_PII)
    if random.random() < 0.2:
        text = text.lower()
    return text


def source_url():
    roll = random.random()
    if roll < 0.18:
        return "mobile-myaccount-NotFound"
    if roll < 0.36:
        return ""
    ios = roll < 0.83
    ctype = pick([("Postpaid", 45), ("Prepaid", 35), ("Mixed", 8), ("Fixed", 4), ("NotLoggedIn", 8)])
    if ctype == "NotLoggedIn":
        segment, chash = "-", "-"
    else:
        segment = pick([("Consumer", 90), ("Enterprise", 10)])
        chash = hashlib.sha256(str(random.getrandbits(64)).encode()).hexdigest()[:32]
    return ios, ctype, segment, chash


def build_url(parts, journey):
    if isinstance(parts, str):
        return parts
    ios, ctype, segment, chash = parts
    code, screen = JOURNEYS[journey][0], JOURNEYS[journey][1]
    version = random.choice(["8.41", "8.42", "8.43", "8.50"])
    if ios:   # iOS: slash-separated, segment before customer type
        return "/".join(["iOS", random.choice(["16.7", "17.5", "18.1", "18.3"]), version,
                         "SelfCareApp", segment, ctype, code, screen, chash])
    return "|".join(["Android", random.choice(["12", "13", "14", "15"]), version,
                     "SelfCareApp", ctype, segment, code, screen, chash])


def fmt(ts):
    return ts.strftime("%d/%m/%Y %H:%M")


def make_row(year):
    journey = pick([(j, v[2]) for j, v in JOURNEYS.items()])
    month = pick(list(MONTH_WEIGHTS.items()))
    start_of_month = datetime(year, month, 1)
    days = ((start_of_month.replace(month=month + 1) if month < 12 else datetime(year + 1, 1, 1))
            - start_of_month).days
    completed = start_of_month + timedelta(days=random.randrange(days),
                                           minutes=random.randrange(7 * 60, 24 * 60))
    started = completed - timedelta(seconds=random.randint(20, 600))
    incident = month in INCIDENT_MONTHS and journey in INCIDENT_JOURNEYS
    mean = JOURNEYS[journey][3] - (0.7 if incident else 0)
    score = min(5, max(1, round(random.gauss(mean, 1.3))))
    reason = pick(REASONS) if score <= 2 else ""
    comment = comment_for(journey, incident) if reason.startswith("Others") and random.random() < 0.7 else ""
    return [journey, f"R_{random.getrandbits(60):015x}", fmt(completed), completed.strftime("%B %Y"),
            str(score), "Yes", reason, comment, fmt(started), fmt(completed),
            f"{journey} CES survey", build_url(source_url(), journey)]


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--rows", type=int, default=20000)
    ap.add_argument("--year", type=int, default=2026)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--out", default="data/synthetic_feedback.csv")
    args = ap.parse_args()
    random.seed(args.seed)

    rows = [make_row(args.year) for _ in range(args.rows)]
    # About 1% of responses are edited later: same Record ID, newer Last Modified (tests the dedupe)
    for original in random.sample(rows, k=args.rows // 100):
        edited = list(original)
        last = datetime.strptime(original[9], "%d/%m/%Y %H:%M") + timedelta(hours=random.randint(1, 48))
        edited[9] = fmt(last)
        rows.append(edited)
    rows.sort(key=lambda r: datetime.strptime(r[2], "%d/%m/%Y %H:%M"))

    with open(args.out, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(HEADER)
        writer.writerows(rows)

    comments = [r[7] for r in rows if r[7]]
    arabic = sum(any("\u0600" <= ch <= "\u06ff" for ch in c) for c in comments)
    print(f"Wrote {len(rows)} rows to {args.out}: {len(comments)} comments, {arabic} with Arabic, "
          f"{len(rows) - args.rows} edited duplicates")


if __name__ == "__main__":
    main()
