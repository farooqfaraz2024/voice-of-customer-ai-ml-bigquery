"""Voice of the customer: interactive demo dashboard.

Reads the demo gold tables built by scripts/build_demo_outputs.py (synthetic
survey data, simulated AI columns) and shows the reports the BigQuery pipeline
produces. Run:

    pip install -r dashboard/requirements.txt
    streamlit run dashboard/app.py
"""
from pathlib import Path

import pandas as pd
import plotly.graph_objects as go
import streamlit as st

DATA = Path(__file__).resolve().parents[1] / "data"

# ---------------------------------------------------------------- look & feel
INK, MUTED, GRID, SURFACE = "#15233B", "#5B6678", "#E6E9EF", "#FFFFFF"
BLUE, BLUE_LIGHT = "#2563A8", "#8DB4DD"
ORANGE, ORANGE_LIGHT = "#C2571A", "#E9A77F"
NEUTRAL = "#B8BEC8"
SCORE_COLORS = {1: ORANGE, 2: ORANGE_LIGHT, 3: NEUTRAL, 4: BLUE_LIGHT, 5: BLUE}
SCORE_LABELS = {1: "Strongly disagree", 2: "Disagree", 3: "Neutral", 4: "Agree", 5: "Strongly agree"}

st.set_page_config(page_title="Voice of the customer", page_icon="📶", layout="wide")
st.markdown(f"""
<style>
@import url('https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@400;500;600;700&family=IBM+Plex+Sans+Arabic:wght@400&display=swap');
html, body, [class*="css"], .stApp {{ font-family: 'IBM Plex Sans', 'IBM Plex Sans Arabic', sans-serif; color: {INK}; }}
.stApp {{ background: #F5F7FA; }}
#MainMenu, footer, header [data-testid="stToolbar"] {{ visibility: hidden; }}
.block-container {{ padding-top: 1.6rem; max-width: 1400px; }}
h1, h2, h3 {{ letter-spacing: -0.01em; }}
.hero {{ display: grid; grid-template-columns: minmax(260px, 300px) 1fr; gap: 28px; align-items: stretch; margin: 6px 0 18px; }}
.ces-card {{ background: {INK}; color: white; border-radius: 14px; padding: 22px 26px; }}
.ces-card .label {{ font-size: 0.9rem; opacity: 0.75; }}
.ces-card .value {{ font-size: 4.2rem; font-weight: 700; line-height: 1.05; margin: 4px 0 2px; }}
.ces-card .scale {{ font-size: 0.95rem; opacity: 0.85; }}
.kpis {{ display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 14px; }}
.kpi {{ background: {SURFACE}; border: 1px solid {GRID}; border-radius: 10px; padding: 14px 16px; }}
.kpi .label {{ font-size: 0.82rem; color: {MUTED}; }}
.kpi .value {{ font-size: 1.6rem; font-weight: 600; margin-top: 2px; }}
.kpi .note {{ font-size: 0.78rem; color: {MUTED}; margin-top: 2px; }}
.strip-title {{ font-size: 0.9rem; color: {MUTED}; margin: 14px 0 4px; }}
.demo-note {{ font-size: 0.85rem; color: {MUTED}; }}
[data-testid="stSidebar"] {{ background: {SURFACE}; border-right: 1px solid {GRID}; }}
.stTabs [data-baseweb="tab-list"] {{ gap: 6px; }}
.stTabs [data-baseweb="tab"] {{ background: {SURFACE}; border: 1px solid {GRID}; border-radius: 8px 8px 0 0; padding: 8px 16px; }}
.stTabs [aria-selected="true"] {{ border-bottom: 3px solid {BLUE}; font-weight: 600; }}
</style>
""", unsafe_allow_html=True)


def style(fig, height=380):
    fig.update_layout(
        height=height, margin=dict(l=10, r=20, t=40, b=10),
        paper_bgcolor="rgba(0,0,0,0)", plot_bgcolor=SURFACE,
        font=dict(family="IBM Plex Sans, sans-serif", color=INK, size=13),
        title_font=dict(size=15), hoverlabel=dict(bgcolor="white", font_size=13),
        legend=dict(orientation="h", yanchor="bottom", y=1.02, x=0))
    fig.update_xaxes(gridcolor=GRID, zeroline=False, linecolor=GRID)
    fig.update_yaxes(gridcolor=GRID, zeroline=False, linecolor=GRID)
    return fig


def ces(series):
    """CES = SUM(score) / COUNT(scores)."""
    return series.sum() / series.count() if series.count() else float("nan")


# ---------------------------------------------------------------- data
@st.cache_data
def load():
    detail = pd.read_csv(DATA / "demo_gold_feedback_detail.csv", parse_dates=["completed_date", "week_start", "month"])
    pains = pd.read_csv(DATA / "demo_gold_feedback_pain_points.csv", parse_dates=["completed_date", "week_start"])
    detail["customer_type"] = detail["customer_type"].fillna("Unknown")
    pains["customer_type"] = pains["customer_type"].fillna("Unknown")
    return detail, pains


detail, pains = load()

# ---------------------------------------------------------------- filters
with st.sidebar:
    st.markdown("### Filters")
    first, last = detail["completed_date"].min().date(), detail["completed_date"].max().date()
    period = st.date_input("Survey completed between", (first, last), min_value=first, max_value=last)
    journeys = st.multiselect("Journey", sorted(detail["journey"].unique()))
    platforms = st.multiselect("Platform", sorted(detail["platform"].unique()))
    ctypes = st.multiselect("Customer type", sorted(detail["customer_type"].unique()))
    st.markdown("---")
    st.markdown('<div class="demo-note">Synthetic survey data. In production the sentiment, intent, '
                'translation and pain-point columns come from Gemini in BigQuery; here they are '
                'simulated so the dashboard runs without a cloud project.</div>', unsafe_allow_html=True)


def apply(df):
    if isinstance(period, tuple) and len(period) == 2:
        df = df[(df["completed_date"].dt.date >= period[0]) & (df["completed_date"].dt.date <= period[1])]
    if journeys:
        df = df[df["journey"].isin(journeys)]
    if platforms:
        df = df[df["platform"].isin(platforms)]
    if ctypes:
        df = df[df["customer_type"].isin(ctypes)]
    return df


d, p = apply(detail), apply(pains)
if d.empty:
    st.warning("No responses match these filters. Widen the date range or clear a filter.")
    st.stop()

# ---------------------------------------------------------------- header + hero
st.markdown("## Voice of the customer")
st.markdown(f'<div class="demo-note">Customer effort survey for a telecom self-care app, '
            f'{d["completed_date"].min():%d %b %Y} to {d["completed_date"].max():%d %b %Y}. '
            f'Question: <i>"It was easy to complete this task"</i>, 1 = strongly disagree, 5 = strongly agree.</div>',
            unsafe_allow_html=True)

n = d["ces_score"].count()
comments = int(d["has_comment"].sum())
agree = (d["ces_band"] == "Agree").mean() * 100
disagree = (d["ces_band"] == "Disagree").mean() * 100
churn = int((d["intent"] == "churn_risk").sum())
arabic = int(d["language"].isin(["ar", "mixed"]).sum())

st.markdown(f"""
<div class="hero">
  <div class="ces-card">
    <div class="label">Customer effort score</div>
    <div class="value">{ces(d['ces_score']):.2f}</div>
    <div class="scale">out of 5, from {n:,} responses</div>
  </div>
  <div class="kpis">
    <div class="kpi"><div class="label">Found it easy</div><div class="value">{agree:.1f}%</div><div class="note">scored 4 or 5</div></div>
    <div class="kpi"><div class="label">Found it difficult</div><div class="value">{disagree:.1f}%</div><div class="note">scored 1 or 2</div></div>
    <div class="kpi"><div class="label">Written comments</div><div class="value">{comments:,}</div><div class="note">{comments / n * 100:.1f}% of responses</div></div>
    <div class="kpi"><div class="label">Arabic or mixed</div><div class="value">{arabic:,}</div><div class="note">translated to English</div></div>
    <div class="kpi"><div class="label">Churn-risk comments</div><div class="value">{churn:,}</div><div class="note">may leave or switch</div></div>
  </div>
</div>
""", unsafe_allow_html=True)

# Score distribution strip: the 1-5 scale itself
dist = d["ces_score"].value_counts(normalize=True).reindex([1, 2, 3, 4, 5], fill_value=0) * 100
strip = go.Figure()
for score, share in dist.items():
    strip.add_bar(
        x=[share], y=[""], orientation="h", name=f"{score} {SCORE_LABELS[score]}",
        marker=dict(color=SCORE_COLORS[score], line=dict(color=SURFACE, width=2)),
        text=f"{share:.0f}%" if share >= 4 else "", textposition="inside", insidetextanchor="middle",
        textfont=dict(color="white" if score in (1, 5) else INK),
        hovertemplate=f"{score} {SCORE_LABELS[score]}: %{{x:.1f}}%<extra></extra>")
strip.update_layout(barmode="stack", showlegend=True, legend_traceorder="normal")
style(strip, height=120).update_layout(margin=dict(l=0, r=0, t=30, b=0), plot_bgcolor="rgba(0,0,0,0)")
strip.update_xaxes(visible=False, range=[0, 100])
strip.update_yaxes(visible=False)
st.markdown('<div class="strip-title">How responses spread across the scale</div>', unsafe_allow_html=True)
st.plotly_chart(strip, use_container_width=True, config={"displayModeBar": False})

# ---------------------------------------------------------------- tabs
tab1, tab2, tab3, tab4 = st.tabs(["Effort by journey", "Why it was difficult", "Pain points", "Read the comments"])

with tab1:
    left, right = st.columns([5, 6])
    by_j = d.groupby("journey").agg(ces=("ces_score", ces), responses=("ces_score", "count"),
                                    difficult=("ces_band", lambda s: (s == "Disagree").mean() * 100)).sort_values("ces")
    overall = ces(d["ces_score"])
    fig = go.Figure(go.Bar(
        x=by_j["ces"], y=by_j.index, orientation="h",
        marker=dict(color=[ORANGE if v < overall else BLUE for v in by_j["ces"]]),
        text=[f"{v:.2f}" for v in by_j["ces"]], textposition="outside",
        customdata=by_j[["responses", "difficult"]],
        hovertemplate="%{y}<br>CES %{x:.2f}<br>%{customdata[0]:,} responses<br>"
                      "%{customdata[1]:.1f}% found it difficult<extra></extra>"))
    fig.add_vline(x=overall, line=dict(color=INK, dash="dot", width=1),
                  annotation_text=f"all journeys {overall:.2f}", annotation_position="top")
    style(fig, 420).update_layout(title="CES by journey (below average in orange)", showlegend=False)
    fig.update_xaxes(range=[1, 5], title="CES (1-5)")
    left.plotly_chart(fig, use_container_width=True, config={"displayModeBar": False})

    grain = right.radio("Trend by", ["Week", "Month"], horizontal=True, label_visibility="collapsed")
    col = "week_start" if grain == "Week" else "month"
    trend = d.groupby(col).agg(ces=("ces_score", ces), responses=("ces_score", "count")).reset_index()
    fig = go.Figure(go.Scatter(
        x=trend[col], y=trend["ces"], name="CES", mode="lines+markers",
        line=dict(color=BLUE, width=2), marker=dict(size=8, line=dict(color=SURFACE, width=2)),
        customdata=trend["responses"],
        hovertemplate="%{x|%d %b %Y}<br>CES %{y:.2f}<br>%{customdata:,} responses<extra></extra>"))
    fig.add_hline(y=overall, line=dict(color=INK, dash="dot", width=1))
    style(fig, 420).update_layout(title=f"CES by {grain.lower()}", showlegend=False)
    pad = max(0.4, (trend["ces"].max() - trend["ces"].min()) * 0.3)
    fig.update_yaxes(title="CES (1-5)", range=[trend["ces"].min() - pad, trend["ces"].max() + pad])
    right.plotly_chart(fig, use_container_width=True, config={"displayModeBar": False})
    right.caption("Hover a point to see how many responses it is based on. Dotted line: average for the selection.")

with tab2:
    hard = d[(d["ces_band"] == "Disagree") & d["reason"].notna()]
    left, right = st.columns([5, 6])
    reasons = hard["reason"].value_counts(normalize=True).sort_values() * 100
    fig = go.Figure(go.Bar(
        x=reasons.values, y=reasons.index, orientation="h", marker=dict(color=ORANGE),
        text=[f"{v:.0f}%" for v in reasons.values], textposition="outside",
        hovertemplate="%{y}: %{x:.1f}% of difficult responses<extra></extra>"))
    style(fig, 400).update_layout(title=f"Reason chosen by the {len(hard):,} customers who found it difficult")
    fig.update_xaxes(title="% of difficult responses", ticksuffix="%", range=[0, reasons.max() * 1.15])
    left.plotly_chart(fig, use_container_width=True, config={"displayModeBar": False})

    matrix = (pd.crosstab(hard["journey"], hard["reason"], normalize="index") * 100).round(0)
    fig = go.Figure(go.Heatmap(
        z=matrix.values, x=matrix.columns, y=matrix.index, colorscale=[[0, SURFACE], [1, ORANGE]],
        text=matrix.values.astype(int), texttemplate="%{text}%", showscale=False,
        hovertemplate="%{y}<br>%{x}: %{z:.0f}%<extra></extra>", xgap=2, ygap=2))
    style(fig, 400).update_layout(title="Reason mix within each journey", margin=dict(l=10, r=10, t=40, b=110))
    fig.update_xaxes(tickangle=-35)
    right.plotly_chart(fig, use_container_width=True, config={"displayModeBar": False})
    st.caption("The dropdown reason is asked only for scores 1 and 2. \"Other (see comment)\" is where the "
               "open text starts, and the Pain points tab explains it.")

with tab3:
    if p.empty:
        st.info("No pain points in this selection.")
    else:
        left, right = st.columns([6, 5])
        top = (p.groupby(["pain_point", "category"])["feedback_id"].nunique()
                .reset_index(name="comments").sort_values("comments"))
        fig = go.Figure(go.Bar(
            x=top["comments"], y=top["pain_point"], orientation="h", marker=dict(color=BLUE),
            text=top["comments"], textposition="outside", customdata=top["category"],
            hovertemplate="%{y}<br>%{customdata}<br>%{x} comments<extra></extra>"))
        style(fig, 480).update_layout(title="Pain points found in the comments")
        fig.update_xaxes(title="Comments", range=[0, top["comments"].max() * 1.15])
        left.plotly_chart(fig, use_container_width=True, config={"displayModeBar": False})

        heat = pd.crosstab(p["pain_point"], p["journey"]).reindex(top["pain_point"][::-1])
        fig = go.Figure(go.Heatmap(
            z=heat.values, x=heat.columns, y=heat.index, colorscale=[[0, SURFACE], [1, BLUE]],
            text=heat.values, texttemplate="%{text}", showscale=False, xgap=2, ygap=2,
            hovertemplate="%{y}<br>%{x}: %{z} comments<extra></extra>"))
        style(fig, 480).update_layout(title="Where each pain point appears")
        fig.update_yaxes(autorange="reversed", showticklabels=False)
        fig.update_xaxes(tickangle=-35)
        fig.update_layout(margin=dict(l=10, r=10, t=40, b=110))
        right.plotly_chart(fig, use_container_width=True, config={"displayModeBar": False})

        mix = (p.drop_duplicates(["feedback_id", "category"]).groupby("category")
                .agg(comments=("feedback_id", "nunique"),
                     churn=("intent", lambda s: (s == "churn_risk").mean() * 100))
                .sort_values("comments", ascending=False).reset_index())
        mix.columns = ["Category", "Comments", "Churn-risk share (%)"]
        st.dataframe(mix.round(1), hide_index=True, use_container_width=True)

with tab4:
    if p.empty:
        st.info("No comments in this selection.")
    else:
        options = p["pain_point"].value_counts().index.tolist()
        chosen = st.selectbox("Pain point", options)
        rows = (p[p["pain_point"] == chosen]
                .merge(d[["feedback_id", "comment_masked", "language"]], on="feedback_id", how="left")
                .sort_values("completed_date", ascending=False))
        st.caption(f"{rows['feedback_id'].nunique()} comments. Personal data was masked before storage; "
                   "Arabic comments show the original next to the English.")
        view = pd.DataFrame({
            "Date": rows["completed_date"].dt.date,
            "Journey": rows["journey"],
            "Score": rows["ces_score"],
            "Sentiment": rows["sentiment"],
            "Intent": rows["intent"].str.replace("_", " "),
            "Comment (English)": rows["comment_english"],
            "Original": rows.apply(lambda r: r["comment_masked"] if r["language"] in ("ar", "mixed") else "", axis=1),
        })
        st.dataframe(view, hide_index=True, use_container_width=True, height=460)

st.markdown("---")
st.markdown('<div class="demo-note">Built on BigQuery: bronze, silver and gold tables, Gemini for translation, '
            'sentiment, intent and pain points, embeddings with k-means for discovering the pain-point taxonomy, '
            'and vector search for matching new problems. See the README for the architecture.</div>',
            unsafe_allow_html=True)
