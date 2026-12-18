"""
================================================================================
CRACK MARGIN SENTINEL - STREAMLIT WORKBENCH
================================================================================
Main Streamlit application for the Crack Margin Sentinel trading workbench.

This app provides:
1. Dashboard with live exposure monitoring
2. Trade recap capture and extraction
3. AI agent chat for analysis and hedge proposals
4. Hedge approval workflow

Run locally: streamlit run main.py
Deploy to Snowflake: Use Streamlit in Snowflake

================================================================================
"""

import streamlit as st
import pandas as pd
import plotly.express as px
import plotly.graph_objects as go
from datetime import datetime
import json

# Import Snowflake session (for Streamlit in Snowflake)
try:
    from snowflake.snowpark.context import get_active_session
    session = get_active_session()
    IN_SNOWFLAKE = True
except:
    IN_SNOWFLAKE = False
    session = None

# Page configuration
st.set_page_config(
    page_title="Crack Margin Sentinel",
    page_icon="🛢️",
    layout="wide",
    initial_sidebar_state="collapsed"
)

# Custom CSS
st.markdown("""
<style>
    .main-header {
        font-size: 2rem;
        font-weight: 700;
        color: #14161a;
    }
    .metric-card {
        background: linear-gradient(135deg, #f8f9fa 0%, #e9ecef 100%);
        padding: 1rem;
        border-radius: 8px;
        border-left: 4px solid #0b5d63;
    }
    .warning-pill {
        background-color: #fff3cd;
        color: #856404;
        padding: 4px 12px;
        border-radius: 20px;
        font-weight: 600;
    }
    .breach-pill {
        background-color: #f8d7da;
        color: #721c24;
        padding: 4px 12px;
        border-radius: 20px;
        font-weight: 600;
    }
    .ok-pill {
        background-color: #d4edda;
        color: #155724;
        padding: 4px 12px;
        border-radius: 20px;
        font-weight: 600;
    }
    .stTabs [data-baseweb="tab-list"] {
        gap: 24px;
    }
</style>
""", unsafe_allow_html=True)

# ============================================================================
# DATA FUNCTIONS
# ============================================================================

@st.cache_data(ttl=60)
def get_book_exposure():
    """Get current exposure by book."""
    if IN_SNOWFLAKE:
        df = session.table("ANALYTICS.BOOK_EXPOSURE").to_pandas()
    else:
        # Mock data for local development
        df = pd.DataFrame({
            'BOOK_ID': ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
            'NET_EXPOSURE_BBL': [620000, 1180000, 1740000, 960000, 480000, 300000],
            'LIMIT_UTILIZATION_PCT': [31.0, 59.0, 87.0, 48.0, 24.0, 15.0],
            'STATUS': ['OK', 'OK', 'WARNING', 'OK', 'OK', 'OK'],
            'HEDGE_RATIO_PCT': [85.0, 70.0, 74.0, 75.0, 80.0, 75.0],
            'MTM_USD': [-500000, -800000, -1900000, -400000, -200000, -100000],
            'CRACK_SPREAD_321': [18.40] * 6,
            'EXPOSURE_LIMIT_BBL': [2000000] * 6
        })
    return df

@st.cache_data(ttl=60)
def get_todays_deals():
    """Get deals booked today."""
    if IN_SNOWFLAKE:
        df = session.sql("""
            SELECT DEAL_ID, BOOK_ID, GRADE, BUY_SELL, VOLUME_BBL,
                   COUNTERPARTY, TO_CHAR(TRADE_TS, 'HH24:MI') AS TRADE_TIME, SOURCE
            FROM RAW.PHYSICAL_DEALS
            WHERE DATE(TRADE_TS) = CURRENT_DATE()
            ORDER BY TRADE_TS DESC
        """).to_pandas()
    else:
        df = pd.DataFrame({
            'DEAL_ID': ['PH-2291', 'PH-2288', 'PH-2280'],
            'BOOK_ID': ['Mar', 'Mar', 'Apr'],
            'GRADE': ['Arab Light', 'Gasoil 10ppm', 'Upper Zakum'],
            'BUY_SELL': ['BUY', 'SELL', 'BUY'],
            'VOLUME_BBL': [1000000, 480000, 600000],
            'COUNTERPARTY': ['Aramco Trading', 'Shell Trading', 'ADNOC Trading'],
            'TRADE_TIME': ['09:40', '08:55', '08:10'],
            'SOURCE': ['ETRM', 'ETRM', 'ETRM']
        })
    return df

@st.cache_data(ttl=60)
def get_prices():
    """Get current benchmark prices."""
    if IN_SNOWFLAKE:
        df = session.sql("""
            SELECT BENCHMARK, PRICE, PRICE_CHANGE
            FROM ANALYTICS.V_LATEST_PRICES
            WHERE TENOR_MONTH = DATE_TRUNC('MONTH', CURRENT_DATE())
            ORDER BY BENCHMARK
        """).to_pandas()
    else:
        df = pd.DataFrame({
            'BENCHMARK': ['BRENT', 'DUBAI', 'GASOIL', 'GASOLINE'],
            'PRICE': [80.15, 78.40, 99.85, 95.10],
            'PRICE_CHANGE': [1.05, 1.20, 0.40, 0.30]
        })
    return df

def get_pending_hedges():
    """Get pending hedge proposals."""
    if IN_SNOWFLAKE:
        df = session.sql("""
            SELECT HEDGE_ID, BOOK_ID, TOTAL_VOLUME_BBL, STATUS,
                   RATIONALE, PROPOSED_TS
            FROM CURATED.PROPOSED_HEDGES
            WHERE STATUS = 'PROPOSED'
            ORDER BY PROPOSED_TS DESC
        """).to_pandas()
    else:
        df = pd.DataFrame(columns=['HEDGE_ID', 'BOOK_ID', 'TOTAL_VOLUME_BBL',
                                   'STATUS', 'RATIONALE', 'PROPOSED_TS'])
    return df

# ============================================================================
# DASHBOARD SECTION
# ============================================================================

def render_dashboard():
    """Render the main dashboard."""

    # Header
    col1, col2 = st.columns([3, 1])
    with col1:
        st.markdown("### 🛢️ Crack Margin Sentinel")
        st.caption("Trading Workbench · Commercial and Supply")

    with col2:
        exposure_df = get_book_exposure()
        mar_data = exposure_df[exposure_df['BOOK_ID'] == 'Mar'].iloc[0] if len(exposure_df) > 0 else None
        if mar_data is not None:
            util = mar_data['LIMIT_UTILIZATION_PCT']
            if util >= 100:
                st.markdown(f'<span class="breach-pill">Limit at {util:.0f}%</span>', unsafe_allow_html=True)
            elif util >= 85:
                st.markdown(f'<span class="warning-pill">Limit at {util:.0f}%</span>', unsafe_allow_html=True)
            else:
                st.markdown(f'<span class="ok-pill">Limit at {util:.0f}%</span>', unsafe_allow_html=True)
        st.caption(f"Refreshed {datetime.now().strftime('%H:%M')}")

    # Key Finding
    if mar_data is not None:
        util = mar_data['LIMIT_UTILIZATION_PCT']
        if util >= 100:
            st.markdown(f"## March book is over its limit at {util:.0f}% and needs a hedge now")
        elif util >= 85:
            st.markdown(f"## March book is at {util:.0f}% of its limit after an unhedged Arab Light cargo")
        else:
            st.markdown(f"## March book is back inside its limit at {util:.0f}% after the approved hedge")

    # Key Metrics
    st.markdown("---")
    prices_df = get_prices()

    col1, col2, col3, col4, col5 = st.columns(5)

    with col1:
        crack = mar_data['CRACK_SPREAD_321'] if mar_data is not None else 18.40
        st.metric("3-2-1 Crack, Mar", f"${crack:.2f}", delta="-$0.80 today", delta_color="inverse")

    with col2:
        exp = mar_data['NET_EXPOSURE_BBL'] / 1e6 if mar_data is not None else 1.74
        st.metric("Net Exposure, Mar", f"{exp:.2f}M bbl", delta="limit 2.0M")

    with col3:
        mtm = mar_data['MTM_USD'] / 1e6 if mar_data is not None else -1.9
        st.metric("MTM Today, All", f"${mtm:.1f}M", delta="physical and paper", delta_color="off")

    with col4:
        hr = mar_data['HEDGE_RATIO_PCT'] if mar_data is not None else 74
        st.metric("Hedge Ratio, Mar", f"{hr:.0f}%", delta="target 75%", delta_color="off")

    with col5:
        # Breach risk (placeholder)
        risk = 62 if mar_data is not None and mar_data['LIMIT_UTILIZATION_PCT'] >= 85 else 15
        st.metric("Breach Risk, 3 days", f"{risk}%", delta="BREACH_RISK_MODEL", delta_color="off")

    # Main content: Chart + Alerts
    st.markdown("---")
    col1, col2 = st.columns([2, 1])

    with col1:
        st.markdown("**Net crack exposure by delivery book, million barrels**")
        st.caption("Limit 2.0M bbl per book · dashed line is the 85% early-warning level")

        # Create exposure chart
        exposure_df = get_book_exposure()
        fig = go.Figure()

        # Bar chart
        colors = ['#c0392b' if x >= 100 else '#0b5d63' if x >= 50 else '#a8d8dc'
                  for x in exposure_df['LIMIT_UTILIZATION_PCT']]

        fig.add_trace(go.Bar(
            x=exposure_df['BOOK_ID'],
            y=exposure_df['NET_EXPOSURE_BBL'] / 1e6,
            marker_color=colors,
            text=[f"{v/1e6:.2f}" for v in exposure_df['NET_EXPOSURE_BBL']],
            textposition='outside'
        ))

        # Limit line
        fig.add_hline(y=2.0, line_dash="solid", line_color="#c0392b", line_width=2,
                      annotation_text="Limit 2.0", annotation_position="right")

        # Early warning line
        fig.add_hline(y=1.7, line_dash="dash", line_color="#b7791f", line_width=1,
                      annotation_text="85%", annotation_position="right")

        fig.update_layout(
            height=350,
            margin=dict(l=40, r=40, t=20, b=40),
            yaxis_title="Million barrels",
            showlegend=False,
            yaxis=dict(range=[0, 2.5])
        )

        st.plotly_chart(fig, use_container_width=True)

    with col2:
        st.markdown("**Live alerts**")

        # Generate alerts based on current data
        if mar_data is not None:
            util = mar_data['LIMIT_UTILIZATION_PCT']
            if util >= 100:
                st.error(f"**Limit breached** on the March book at {util:.0f}%. Head of Risk sign-off required.")
            elif util >= 85:
                st.warning(f"**Early warning**: March book at {util:.0f}% of limit; breach risk 62% within 3 days.")

        st.info("**09:41** · Unhedged 1.0M bbl Arab Light (PH-2291) added to the March book.")
        st.info("**09:30** · Dubai up $1.20 since open; gasoil up $0.40. Crack narrowed $0.80.")

        st.markdown("**Benchmark moves today, $/bbl**")
        prices_df = get_prices()
        st.dataframe(prices_df, hide_index=True, use_container_width=True)


# ============================================================================
# RECAP CAPTURE SECTION
# ============================================================================

def render_recap_capture():
    """Render the trade recap capture section."""

    st.markdown("### Capture a trade recap")
    st.caption("Paste the recap as the trader received it. The fine-tuned extraction model turns it into a deal row.")

    col1, col2 = st.columns(2)

    with col1:
        st.markdown("**Recap text**")

        # Sample recaps
        samples = {
            "Crude purchase": "Done: we bought 250 kb Murban, FOB Fujairah, Mar 18-20 laycan, Murban IFAD + 0.85, pricing Mar avg, 1% tol. Cpty ADNOC Trading.",
            "Gasoil sale": "Confirming we sold 300 kb gasoil 10ppm, CIF Jebel Ali, Mar 22-24 laycan, Platts gasoil + 1.25, pricing BL month avg, 5% tol.",
            "Incomplete recap": "Done Arab Medium FOB Ras Tanura, OSP - 0.20, pricing BL month avg Dubai. Vol and laycan tbc."
        }

        sample_choice = st.selectbox("Load sample:", [""] + list(samples.keys()))
        default_text = samples.get(sample_choice, "")

        recap_text = st.text_area(
            "Enter recap:",
            value=default_text,
            height=150,
            label_visibility="collapsed"
        )

        if st.button("🔍 Extract with LLM", type="primary"):
            if recap_text:
                with st.spinner("Calling PROCESS_RECAP with the fine-tuned model..."):
                    if IN_SNOWFLAKE:
                        result = session.call("CURATED.PROCESS_RECAP", recap_text, None)
                        st.session_state['extraction_result'] = result
                    else:
                        # Mock extraction
                        st.session_state['extraction_result'] = {
                            'recap_id': 'RC-3001',
                            'extracted_id': 'EX-1001',
                            'extracted_fields': {
                                'grade': 'Murban',
                                'buy_sell': 'BUY',
                                'volume_bbl': 250000,
                                'incoterm': 'FOB',
                                'port': 'Fujairah',
                                'laycan': 'Mar 18-20',
                                'price_basis': 'Murban IFAD',
                                'premium': 0.85,
                                'pricing_period': 'Mar avg',
                                'tolerance_pct': 1,
                                'counterparty': 'ADNOC Trading'
                            },
                            'confidence': 0.95,
                            'missing_fields': [],
                            'book_id': 'Mar',
                            'status': 'COMPLETE'
                        }
            else:
                st.error("Please enter recap text first.")

    with col2:
        st.markdown("**Extraction steps**")

        # Progress indicator
        if 'extraction_result' in st.session_state:
            st.progress(0.5, "LLM extracted ✓")

            result = st.session_state['extraction_result']
            fields = result.get('extracted_fields', {})

            st.markdown("**Extracted fields:**")

            # Display fields in a form
            with st.form("extracted_fields"):
                cols = st.columns(2)

                with cols[0]:
                    grade = st.text_input("Grade *", value=fields.get('grade', ''))
                    buy_sell = st.selectbox("Buy/Sell *", ['BUY', 'SELL'],
                                            index=0 if fields.get('buy_sell') == 'BUY' else 1)
                    volume = st.number_input("Volume (bbl) *", value=fields.get('volume_bbl', 0))
                    book = st.selectbox("Book", ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
                                        index=['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'].index(
                                            result.get('book_id', 'Mar')))

                with cols[1]:
                    incoterm = st.text_input("Incoterm", value=fields.get('incoterm', ''))
                    port = st.text_input("Port", value=fields.get('port', ''))
                    price_basis = st.text_input("Price basis *", value=fields.get('price_basis', ''))
                    premium = st.number_input("Premium $/bbl", value=float(fields.get('premium', 0)))

                counterparty = st.text_input("Counterparty", value=fields.get('counterparty', ''))

                col1, col2 = st.columns(2)
                with col1:
                    if st.form_submit_button("✅ Confirm and book", type="primary"):
                        st.success(f"Deal booked to {book} book!")
                        if 'extraction_result' in st.session_state:
                            del st.session_state['extraction_result']

                with col2:
                    if st.form_submit_button("❌ Reject"):
                        st.info("Recap rejected.")
                        if 'extraction_result' in st.session_state:
                            del st.session_state['extraction_result']

            st.caption(f"Confidence: {result.get('confidence', 0)*100:.0f}% · Model: CRACK_RECAP_EXTRACTOR (fine-tuned)")
        else:
            st.info("Extracted deal fields appear here. Missing fields are flagged for the trader to fill before booking.")

    # Deals booked today
    st.markdown("---")
    st.markdown("**Deals booked today**")
    deals_df = get_todays_deals()
    st.dataframe(deals_df, hide_index=True, use_container_width=True)


# ============================================================================
# AGENT CHAT SECTION
# ============================================================================

def render_agent_chat():
    """Render the AI agent chat interface."""

    st.markdown("### Ask the agent")
    st.caption("The agent uses Cortex Analyst, stress-test tools, and Cortex Search over the risk policy.")

    col1, col2 = st.columns([2, 1])

    with col1:
        # Chat container
        chat_container = st.container(height=400)

        with chat_container:
            # Initialize chat history
            if 'messages' not in st.session_state:
                st.session_state.messages = [
                    {
                        'role': 'assistant',
                        'content': '🔔 **Alert · Task + Alert on BOOK_EXPOSURE**\n\nNet crack exposure on the March book is at **87%** of limit, up from 61% this morning. Breach risk within 3 days: **62%**.'
                    }
                ]

            # Display messages
            for msg in st.session_state.messages:
                with st.chat_message(msg['role']):
                    st.markdown(msg['content'])

        # Quick action buttons
        st.markdown("**Quick questions:**")
        cols = st.columns(4)
        quick_questions = [
            "Why did exposure jump?",
            "What if Dubai rises $3?",
            "What should I do?",
            "What does the risk policy say?"
        ]

        for i, q in enumerate(quick_questions):
            if cols[i].button(q, key=f"quick_{i}"):
                handle_user_message(q)

        # Chat input
        user_input = st.chat_input("Ask about exposure, crack spread or hedges")
        if user_input:
            handle_user_message(user_input)

    with col2:
        st.markdown("**Proposed hedges**")
        hedges_df = get_pending_hedges()

        if len(hedges_df) > 0:
            for _, row in hedges_df.iterrows():
                st.markdown(f"**{row['HEDGE_ID']}**")
                st.caption(f"{row['TOTAL_VOLUME_BBL']/1e6:.2f}M bbl · {row['STATUS']}")
                col1, col2 = st.columns(2)
                if col1.button("✅ Approve", key=f"approve_{row['HEDGE_ID']}"):
                    st.success("Approved!")
                if col2.button("❌ Decline", key=f"decline_{row['HEDGE_ID']}"):
                    st.info("Declined.")
        else:
            st.info("None yet. Ask the agent what to do.")

        st.markdown("**Audit log**")
        st.caption("Agent actions and approvals are logged here.")
        # Placeholder for audit log
        if 'audit_log' not in st.session_state:
            st.session_state.audit_log = [
                "09:45 · Alert sent to the March book desk: utilisation 87%."
            ]

        for log in st.session_state.audit_log[-5:]:
            st.caption(log)


def handle_user_message(message):
    """Handle a user message in the chat."""

    # Add user message
    st.session_state.messages.append({'role': 'user', 'content': message})

    # Generate response based on message content
    response = generate_agent_response(message)

    # Add assistant response
    st.session_state.messages.append({'role': 'assistant', 'content': response})

    # Rerun to update the UI
    st.rerun()


def generate_agent_response(message):
    """Generate an agent response (mock or real)."""

    msg_lower = message.lower()
    exposure_df = get_book_exposure()
    mar_data = exposure_df[exposure_df['BOOK_ID'] == 'Mar'].iloc[0] if len(exposure_df) > 0 else None

    if 'policy' in msg_lower or 'rule' in msg_lower or 'escalat' in msg_lower:
        return """🔍 **Cortex Search · RISK_POLICY_DOCS**

Sample policy 4.2: at **85%** of a book limit the desk head is notified; above **90%** any new risk needs Head of Risk sign-off; a breach must be cured within one trading day and reported to the risk committee."""

    elif 'why' in msg_lower or 'jump' in msg_lower or 'driver' in msg_lower or 'change' in msg_lower:
        exp = mar_data['NET_EXPOSURE_BBL'] / 1e6 if mar_data else 1.74
        return f"""📊 **Cortex Analyst · BOOK_EXPOSURE, PHYSICAL_DEALS, PRICE_CURVES**

March book exposure is **{exp:.2f}M bbl**, up from 1.22M at the open. Drivers:

| Driver | Effect |
|--------|--------|
| PH-2291 Arab Light bought at 09:40, no hedge | +1.00M bbl |
| PH-2288 gasoil sold, locks part of the margin | −0.48M bbl |

Prices moved against you too: Dubai rose $1.20 while gasoil rose only $0.40, so the 3-2-1 crack narrowed $0.80 to $18.40."""

    elif 'what if' in msg_lower or 'stress' in msg_lower or '$' in msg_lower:
        exp = mar_data['NET_EXPOSURE_BBL'] / 1e6 if mar_data else 1.74
        shock = 3  # Default $3 shock
        loss = exp * shock
        return f"""📉 **Stress test tool · CRACK_MTM_MODEL v3 with Dubai +${shock}**

If Dubai rises **${shock}** with products flat, the open March barrels lose about **${loss:.1f}M** MTM. That is {'over' if loss > 5 else 'inside'} the $5M daily loss limit. Breach risk would rise to about 85%."""

    elif 'do' in msg_lower or 'hedge' in msg_lower or 'recommend' in msg_lower or 'should' in msg_lower:
        util = mar_data['LIMIT_UTILIZATION_PCT'] if mar_data else 87
        exp = mar_data['NET_EXPOSURE_BBL'] / 1e6 if mar_data else 1.74
        target = 1.2  # 60% of 2M
        need = exp - target

        return f"""🛡️ **Hedge tool · Cortex Search: risk policy**

To bring the March book from {util:.0f}% to 60% of limit, hedge about **{need:.2f}M bbl**:

| Instrument | Volume |
|------------|--------|
| Buy Dubai swap, Mar | {int(need * 0.6 * 1e6):,} bbl |
| Sell gasoil swap, Mar | {int(need * 0.4 * 1e6):,} bbl |

Estimated execution cost about ${int((need * 1e6) * 0.05 / 1e3)}k at a $0.05/bbl spread. {'Above 90%, so policy 4.2 needs Head of Risk sign-off.' if util >= 90 else 'Below 90%, so desk-head approval is enough under policy 4.2.'}

[✅ Approve and draft ticket] [❌ Decline]"""

    else:
        return """🤖 **Agent**

I can explain why exposure moved, stress-test a price move ("what if Dubai rises $2?"), propose a hedge, or check the risk policy. What would you like to know?"""


# ============================================================================
# MAIN APP
# ============================================================================

def main():
    """Main application entry point."""

    # Tabs for different sections
    tabs = st.tabs(["📊 Dashboard", "📝 Capture Recap", "💬 Ask Agent"])

    with tabs[0]:
        render_dashboard()

    with tabs[1]:
        render_recap_capture()

    with tabs[2]:
        render_agent_chat()


if __name__ == "__main__":
    main()
