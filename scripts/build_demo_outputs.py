#!/usr/bin/env python3
"""Build demo versions of the two gold tables from the synthetic survey file.

The real pipeline runs in BigQuery and uses Gemini for translation, sentiment,
intent and pain points. To let anyone explore the dashboard without a Google
Cloud project, this script reproduces the silver and gold logic in pandas and
*simulates* the AI step: because the synthetic comments were generated from
known themes, each comment's pain points are looked up instead of inferred.

    python3 scripts/build_demo_outputs.py

Writes data/demo_gold_feedback_detail.csv, data/demo_gold_feedback_pain_points.csv
and data/demo_pain_point_taxonomy.csv. The AI columns are simulated.
"""
import random
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from generate_synthetic_data import THEMES  # noqa: E402

# Demo taxonomy: one pain point per synthetic theme (the real one is discovered by k-means)
TAXONOMY = {
    "app_crash":           ("App crashing or freezing",               "App and login",
                            "The app closes, freezes or hangs during a task."),
    "otp":                 ("Verification code not received",         "App and login",
                            "OTP or login code missing, late or expired."),
    "payment_failed":      ("Payment failed or declined",             "Payments and refunds",
                            "Card or wallet payment fails, sometimes after money is taken."),
    "high_bill":           ("Unexpected charges on the bill",         "Billing and charges",
                            "Bill higher than the plan price or charges the customer did not expect."),
    "recharge_missing":    ("Recharge not added to balance",          "Payments and refunds",
                            "Successful recharge but the credit does not appear."),
    "addon_inactive":      ("Purchased add-on not activated",         "Plans and offers",
                            "Data or bundle bought but not active or missing."),
    "plan_renewal":        ("Plan changes or unwanted renewals",      "Plans and offers",
                            "Cannot change plan, or plan changed or renewed without consent."),
    "cancellation":        ("Hard to cancel a contract or service",   "Contracts and cancellation",
                            "No way to cancel in the app, or sent to a shop to cancel."),
    "slow_internet":       ("Slow or unstable internet",              "Network and internet",
                            "Low speed, disconnections or no coverage."),
    "support_unreachable": ("Cannot reach customer support",          "Customer support",
                            "Long waits, unanswered calls, chats or e-mails."),
    "complaint_open":      ("Complaint not resolved",                 "Customer support",
                            "Ticket open for long, closed unsolved, or problem reported repeatedly."),
    "esim":                ("eSIM activation problems",               "Account and ID",
                            "QR code fails, activation pending, or shop visit needed."),
    "unclear_info":        ("Prices and terms not clear",             "Pricing",
                            "Prices, terms or offers hard to understand or compare."),
}

# English meaning of each Arabic wording used by the generator ("translation")
ARABIC_EN = {
    "التطبيق يتوقف عند فتح صفحة الدفع": "The app stops when I open the payment page",
    "التطبيق بطيء جدا ويعلق": "The app is very slow and freezes",
    "لم يصلني رمز التحقق": "I did not receive the verification code",
    "لا أستطيع تسجيل الدخول": "I cannot log in",
    "فشل الدفع ولكن تم خصم المبلغ": "The payment failed but the amount was deducted",
    "الدفع بالبطاقة لا يعمل": "Card payment does not work",
    "الفاتورة أعلى من سعر الباقة": "The bill is higher than the plan price",
    "تم احتساب رسوم لم أطلبها": "I was charged fees I did not ask for",
    "تم الشحن ولكن الرصيد لم يتغير": "I recharged but the balance did not change",
    "اشتريت باقة إضافية ولم يتم تفعيلها": "I bought an add-on and it was not activated",
    "تم تجديد الباقة بدون موافقتي": "The plan was renewed without my consent",
    "لا يوجد خيار لتغيير الباقة": "There is no option to change the plan",
    "لا أستطيع إلغاء العقد من التطبيق": "I cannot cancel the contract from the app",
    "الإنترنت بطيء جدا": "The internet is very slow",
    "الانترنت ينقطع باستمرار": "The internet keeps disconnecting",
    "لا أحد يرد على الاتصال": "Nobody answers the call",
    "لم أتمكن من التواصل مع خدمة العملاء": "I could not reach customer service",
    "قدمت شكوى منذ أسبوعين ولم يتم حلها": "I filed a complaint two weeks ago and it was not resolved",
    "لم يتم تفعيل الشريحة الإلكترونية": "The eSIM was not activated",
    "المعلومات غير واضحة": "The information is not clear",
    "تطبيق ممتاز وسهل": "Excellent and easy app",
    "الرجاء المساعدة": "Please help",
    "شكرا": "Thank you",
}

REASON_MAP = {
    "Not user friendly": ("Not user friendly", "Ease of use"),
    "Too many steps": ("Too many steps", "Ease of use"),
    "Could not find what I needed": ("Hard to find", "Ease of use"),
    "Information not clear": ("Information not clear", "Information"),
    "Payment issue": ("Payment issue", "Payments"),
    "Technical error": ("Technical error", "Service"),
    "Others, Please Specify": ("Other (see comment)", "Other"),
}

# phrase (lower case) -> theme, for both languages
PHRASE_THEME = {}
for theme, (_, _, english, arabic) in THEMES.items():
    for text in english + arabic:
        PHRASE_THEME[text.lower()] = theme


def mask(text):
    """Python twin of fn_mask_pii (same order of rules)."""
    import re
    if not isinstance(text, str):
        return text
    text = text.translate(str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹", "01234567890123456789"))
    text = re.sub(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}", "[EMAIL]", text)
    text = re.sub(r"(\+|00)?(971[\s-]?0?|0)5[0-9]([\s-]?[0-9]){7}", "[MOBILE]", text)
    return re.sub(r"[0-9]{7,}", "[NUMBER]", text)


def parse_url(url):
    """Python twin of the Source URL parsing in sp_build_silver."""
    parts = url.split("|") if "|" in url else url.split("/") if "/" in url else []
    get = lambda i: parts[i] if len(parts) > i else None  # noqa: E731
    types, segments = {"Postpaid", "Prepaid", "Mixed", "Fixed"}, {"Consumer", "Enterprise"}
    if not parts:
        return "Unknown", None, None, None, None
    ctype = next((p for p in (get(4), get(5)) if p in types),
                 "Not logged in" if "NotLoggedIn" in (get(4), get(5)) else "Unknown")
    platform = "iOS" if get(0).startswith("iOS") else "Android" if get(0).startswith("Android") else "Unknown"
    version = get(2)
    if version and len(version.split(".")) == 2 and len(version.split(".")[1]) == 2:
        major, minor = version.split(".")
        version = f"{major}.{minor[0]}.{minor[1]}"
    return platform, version, ctype, get(6), get(7)


def simulate_ai(comment, rng):
    """Stand-in for Gemini: translation, themes, sentiment and intent."""
    pieces = [p.strip() for p in comment.split(". ")]
    english, themes = [], []
    for piece in pieces:
        for extra in ("الرجاء المساعدة", "شكرا"):
            if piece.endswith(" " + extra):
                piece = piece[: -len(extra) - 1]
        for pii in (" call me on [MOBILE]", " my number is [MOBILE]", " my email is [EMAIL]",
                    " account [NUMBER] please check"):
            piece = piece.replace(pii, "")
        theme = PHRASE_THEME.get(piece.lower())
        if theme:
            themes.append(theme)
        english.append(ARABIC_EN.get(piece, piece))
    is_arabic = any("\u0600" <= ch <= "\u06ff" for ch in comment)
    comment_en = ". ".join(english) if is_arabic else None
    problems = [t for t in themes if t != "positive"]
    if not problems:
        sentiment, intent = ("mixed" if "could be faster" in comment.lower() else "positive"), "praise"
    else:
        sentiment = "negative" if rng.random() > 0.08 else "mixed"
        churn_prone = {"cancellation", "high_bill", "support_unreachable", "slow_internet", "plan_renewal"}
        intent = "churn_risk" if set(problems) & churn_prone and rng.random() < 0.18 else \
                 "request" if rng.random() < 0.1 else "complaint"
    return comment_en, sentiment, intent, list(dict.fromkeys(problems))


def main():
    rng = random.Random(7)
    raw = pd.read_csv(ROOT / "data" / "synthetic_feedback.csv", dtype=str, keep_default_na=False)

    # silver: parse, keep the latest version of each Record ID
    df = pd.DataFrame({
        "feedback_id": raw["Record ID"],
        "journey": raw["Journey"],
        "completed_at": pd.to_datetime(raw["Completed"], format="%d/%m/%Y %H:%M"),
        "last_modified_at": pd.to_datetime(raw["Last Modified"], format="%d/%m/%Y %H:%M"),
        "started_at": pd.to_datetime(raw["Started"], format="%d/%m/%Y %H:%M"),
        "ces_score": pd.to_numeric(raw["CES Score"]),
        "reason_q2": raw["Reason (Q2)"].replace("", None),
        "comment_masked": raw["Other - Specify (Q3)"].replace("", None).map(mask),
        "source_url": raw["Source URL"],
    })
    df = df.sort_values("last_modified_at").drop_duplicates("feedback_id", keep="last")
    parsed = df["source_url"].map(parse_url)
    df["platform"], df["app_version"], df["customer_type"], df["journey_code"], df["screen_name"] = zip(*parsed)

    taxonomy = pd.DataFrame(
        [(f"PP{i:03d}", name, cat, desc, theme)
         for i, (theme, (name, cat, desc)) in enumerate(sorted(TAXONOMY.items(), key=lambda kv: (kv[1][1], kv[1][0])), 1)],
        columns=["pain_point_id", "pain_point", "category", "description", "theme"])
    theme_to_row = taxonomy.set_index("theme")

    # gold detail
    df["completed_date"] = df["completed_at"].dt.date
    df["week_start"] = (df["completed_at"] - pd.to_timedelta(df["completed_at"].dt.weekday, unit="D")).dt.date
    df["month"] = df["completed_at"].dt.to_period("M").dt.to_timestamp().dt.date
    df["ces_band"] = pd.cut(df["ces_score"], [0, 2, 3, 5], labels=["Disagree", "Neutral", "Agree"]).astype(str)
    df["reason"] = df["reason_q2"].map(lambda r: REASON_MAP.get(r, (r, None))[0] if r else None)
    df["reason_group"] = df["reason_q2"].map(lambda r: REASON_MAP.get(r, (None, None))[1] if r else None)
    df["has_comment"] = df["comment_masked"].notna()
    df["survey_seconds"] = (df["completed_at"] - df["started_at"]).dt.total_seconds().astype(int)

    ai_rows, pain_rows = {}, []
    for fid, comment in df.loc[df["has_comment"], ["feedback_id", "comment_masked"]].itertuples(index=False):
        comment_en, sentiment, intent, themes = simulate_ai(comment, rng)
        ai_rows[fid] = (comment_en, sentiment, intent, themes)
        for theme in themes:
            row = theme_to_row.loc[theme]
            pain_rows.append((fid, row["pain_point_id"], row["pain_point"], row["category"]))

    def lang(text):
        if not isinstance(text, str):
            return None
        ar = any("\u0600" <= ch <= "\u06ff" for ch in text)
        en = any(ch.isascii() and ch.isalpha() for ch in text)
        return "mixed" if ar and en else "ar" if ar else "en"

    df["language"] = df["comment_masked"].map(lang)
    df["comment_english"] = [
        (ai_rows[f][0] or c) if f in ai_rows else None for f, c in zip(df["feedback_id"], df["comment_masked"])]
    df["sentiment"] = df["feedback_id"].map(lambda f: ai_rows[f][1] if f in ai_rows else None)
    df["intent"] = df["feedback_id"].map(lambda f: ai_rows[f][2] if f in ai_rows else None)

    pains = pd.DataFrame(pain_rows, columns=["feedback_id", "pain_point_id", "pain_point", "category"])
    agg = pains.groupby("feedback_id").agg(
        pain_points=("pain_point", lambda s: ", ".join(sorted(set(s)))),
        pain_categories=("category", lambda s: ", ".join(sorted(set(s)))),
        pain_point_count=("pain_point", "size"))
    df = df.merge(agg, how="left", left_on="feedback_id", right_index=True)
    df["pain_point_count"] = df["pain_point_count"].fillna(0).astype(int)

    detail_cols = ["feedback_id", "week_start", "completed_date", "month", "journey", "ces_score", "ces_band",
                   "reason_q2", "reason", "reason_group", "has_comment", "language", "comment_masked",
                   "comment_english", "sentiment", "intent", "pain_points", "pain_categories",
                   "pain_point_count", "platform", "app_version", "customer_type", "journey_code",
                   "screen_name", "survey_seconds"]
    detail = df[detail_cols].sort_values("completed_date")
    pain_points = pains.merge(
        detail[["feedback_id", "week_start", "completed_date", "month", "journey", "ces_score", "ces_band",
                "reason", "sentiment", "intent", "comment_english", "platform", "customer_type"]],
        on="feedback_id")

    out = ROOT / "data"
    detail.to_csv(out / "demo_gold_feedback_detail.csv", index=False)
    pain_points.to_csv(out / "demo_gold_feedback_pain_points.csv", index=False)
    taxonomy.drop(columns="theme").to_csv(out / "demo_pain_point_taxonomy.csv", index=False)
    print(f"Detail: {len(detail)} rows ({int(detail['has_comment'].sum())} comments); "
          f"pain points: {len(pain_points)} rows; taxonomy: {len(taxonomy)} pain points")


if __name__ == "__main__":
    main()
