from flask import Flask, request, jsonify
from flask_cors import CORS
from duckduckgo_search import DDGS
import os
import requests
import json
import base64
import math
import datetime
import re
import io
import warnings
from dotenv import load_dotenv

load_dotenv()
try:
    from pypdf import PdfReader
    HAS_PYPDF = True
except ImportError:
    HAS_PYPDF = False
from chatbot_memory import (
    ensure_user, save_message, get_recent_history,
    save_preferences, get_all_preferences, get_memory_summary,
    clear_user_memory, get_stats,
)
warnings.filterwarnings("ignore")

app = Flask(__name__)
CORS(app)

GROQ_API_KEY = os.environ.get("GROQ_API_KEY", "")
GROQ_URL = "https://api.groq.com/openai/v1/chat/completions"

# ─── Groq helper ──────────────────────────────────────────────────────────────

def call_groq(messages: list, system: str, max_tokens: int = 1024, temp: float = 0.7) -> str:
    payload = {
        "model": "llama-3.3-70b-versatile",
        "messages": [{"role": "system", "content": system}] + messages,
        "max_tokens": max_tokens,
        "temperature": temp,
    }
    headers = {"Authorization": f"Bearer {GROQ_API_KEY}", "Content-Type": "application/json"}
    r = requests.post(GROQ_URL, headers=headers, data=json.dumps(payload), verify=False, timeout=30)
    if r.status_code == 200:
        return r.json()["choices"][0]["message"]["content"]
    raise Exception(r.json().get("error", {}).get("message", "Groq API error"))

# ─── PHASE 5: TOOL CALLING ────────────────────────────────────────────────────

TOOLS = {
    "calculator": {
        "description": "Evaluate math expressions: arithmetic, algebra, trigonometry",
        "triggers": ["calculate", "compute", "math", "=", "+", "-", "*", "/", "percent", "%",
                     "square root", "sqrt", "power", "multiply", "divide", "add", "subtract",
                     "how much is", "what is", "solve"],
    },
    "weather": {
        "description": "Get real-time weather for any city",
        "triggers": ["weather", "temperature", "forecast", "raining", "sunny", "cloudy",
                     "humidity", "wind speed", "hot", "cold", "celsius", "fahrenheit"],
    },
    "currency": {
        "description": "Convert between currencies with live rates",
        "triggers": ["convert", "currency", "usd", "eur", "gbp", "pkr", "inr", "exchange rate",
                     "dollar", "euro", "pound", "rupee", "yen", "yuan", "how many"],
    },
    "datetime": {
        "description": "Get current date, time, day of week, or calculate date differences",
        "triggers": ["date", "time", "today", "what day", "current time", "what time",
                     "day of week", "year", "month", "how many days"],
    },
    "web_search": {
        "description": "Search the web for latest news and information",
        "triggers": ["latest", "recent", "news", "current", "update", "2025", "2026",
                     "trending", "who is", "what happened", "search", "find out", "look up"],
    },
    "document_reader": {
        "description": "Read and analyze uploaded files or images",
        "triggers": ["attached", "uploaded", "file", "image", "document", "read this", "analyze this"],
    },
}


def detect_tool(query: str, has_attachments: bool = False) -> str | None:
    """Use AI to pick the best tool for the query, returns tool name or None."""
    q = query.lower()

    if has_attachments:
        return "document_reader"

    # Quick keyword routing first
    if any(t in q for t in TOOLS["calculator"]["triggers"]):
        # Check it's actually math-like
        if re.search(r'[\d\+\-\*\/\^]|sqrt|square|percent', q):
            return "calculator"

    if any(t in q for t in TOOLS["weather"]["triggers"]):
        return "weather"

    currency_hits = sum(1 for t in TOOLS["currency"]["triggers"] if t in q)
    if currency_hits >= 2:
        return "currency"

    if any(t in q for t in TOOLS["datetime"]["triggers"]) and not any(
        t in q for t in ["news", "latest", "who is"]):
        return "datetime"

    if any(t in q for t in TOOLS["web_search"]["triggers"]):
        return "web_search"

    # Ask AI for ambiguous queries
    tool_names = list(TOOLS.keys()) + ["none"]
    tool_desc = "\n".join([f"- {k}: {v['description']}" for k, v in TOOLS.items()])
    result = call_groq(
        [{"role": "user", "content": f"Query: {query}"}],
        system=f"""You are a tool router. Pick the best tool for this query.
Available tools:
{tool_desc}
- none: answer from knowledge

Respond with ONLY the tool name (one word): {', '.join(tool_names)}""",
        max_tokens=10, temp=0.1,
    )
    tool = result.strip().lower().split()[0]
    return tool if tool in TOOLS else None


# ─── Tool implementations ─────────────────────────────────────────────────────

def tool_calculator(expression: str) -> dict:
    try:
        clean = expression.replace('^', '**').replace('×', '*').replace('÷', '/')
        # Safe eval: only math functions and operators
        safe_env = {
            "__builtins__": {},
            "sqrt": math.sqrt, "abs": abs, "round": round,
            "sin": math.sin, "cos": math.cos, "tan": math.tan,
            "log": math.log, "log2": math.log2, "log10": math.log10,
            "pi": math.pi, "e": math.e, "pow": pow, "floor": math.floor,
            "ceil": math.ceil, "factorial": math.factorial,
        }
        result = eval(clean, safe_env)
        if isinstance(result, float):
            result = round(result, 10)
        return {
            "success": True,
            "expression": expression,
            "result": str(result),
            "display": f"{expression} = {result}",
        }
    except Exception as ex:
        return {"success": False, "error": str(ex), "display": f"Math error: {ex}"}


def tool_weather(city: str) -> dict:
    try:
        r = requests.get(f"https://wttr.in/{city}?format=j1", timeout=10, verify=False)
        if r.status_code == 200:
            d = r.json()
            cur = d['current_condition'][0]
            area = d['nearest_area'][0]
            area_name = area['areaName'][0]['value']
            country = area['country'][0]['value']
            return {
                "success": True,
                "city": f"{area_name}, {country}",
                "temp_c": cur['temp_C'],
                "temp_f": cur['temp_F'],
                "feels_like_c": cur['FeelsLikeC'],
                "condition": cur['weatherDesc'][0]['value'],
                "humidity": cur['humidity'],
                "wind_kmph": cur['windspeedKmph'],
                "visibility": cur['visibility'],
                "uv_index": cur.get('uvIndex', 'N/A'),
                "display": (
                    f"🌍 {area_name}, {country}\n"
                    f"🌡️ {cur['temp_C']}°C / {cur['temp_F']}°F  (Feels {cur['FeelsLikeC']}°C)\n"
                    f"☁️ {cur['weatherDesc'][0]['value']}\n"
                    f"💧 Humidity: {cur['humidity']}%   💨 Wind: {cur['windspeedKmph']} km/h"
                ),
            }
        return {"success": False, "error": f"City not found: {city}", "display": f"Could not find weather for '{city}'"}
    except Exception as ex:
        return {"success": False, "error": str(ex), "display": f"Weather error: {ex}"}


def tool_currency(amount: float, from_cur: str, to_cur: str) -> dict:
    try:
        r = requests.get(f"https://api.exchangerate-api.com/v4/latest/{from_cur.upper()}", timeout=10, verify=False)
        if r.status_code == 200:
            rates = r.json().get('rates', {})
            to_upper = to_cur.upper()
            if to_upper in rates:
                rate = rates[to_upper]
                converted = amount * rate
                return {
                    "success": True,
                    "from": f"{amount} {from_cur.upper()}",
                    "to": f"{converted:.2f} {to_upper}",
                    "rate": rate,
                    "display": (
                        f"💱 Currency Conversion\n"
                        f"{amount} {from_cur.upper()} = {converted:.2f} {to_upper}\n"
                        f"Rate: 1 {from_cur.upper()} = {rate:.4f} {to_upper}"
                    ),
                }
        return {"success": False, "error": "Rate unavailable", "display": "Currency rate unavailable"}
    except Exception as ex:
        return {"success": False, "error": str(ex), "display": f"Currency error: {ex}"}


def tool_datetime(query: str = "") -> dict:
    now = datetime.datetime.now()
    utc_now = datetime.datetime.utcnow()
    weekday = now.strftime('%A')
    return {
        "success": True,
        "date": now.strftime('%Y-%m-%d'),
        "time": now.strftime('%H:%M:%S'),
        "weekday": weekday,
        "formatted": now.strftime('%B %d, %Y'),
        "utc": utc_now.strftime('%Y-%m-%d %H:%M UTC'),
        "display": (
            f"📅 {weekday}, {now.strftime('%B %d, %Y')}\n"
            f"🕐 {now.strftime('%I:%M:%S %p')} (Local)\n"
            f"🌐 {utc_now.strftime('%H:%M UTC')}"
        ),
    }


def extract_calc_expression(query: str) -> str:
    """Try to extract a math expression from natural language."""
    # Remove common words
    clean = query.lower()
    clean = re.sub(r'(calculate|compute|what is|solve|evaluate|how much is|find)', '', clean)
    clean = clean.replace('squared', '**2').replace('cubed', '**3')
    clean = clean.replace('square root of', 'sqrt(').replace('sqrt of', 'sqrt(')
    clean = clean.replace('x', '*').replace('×', '*').replace('÷', '/')
    # If we added sqrt( we need to close it
    if 'sqrt(' in clean and ')' not in clean:
        clean += ')'
    return clean.strip()


def extract_weather_city(query: str) -> str:
    """Extract city name from weather query."""
    result = call_groq(
        [{"role": "user", "content": query}],
        system="Extract ONLY the city or location name from this weather query. Reply with just the city name, nothing else.",
        max_tokens=20, temp=0.1,
    )
    return result.strip()


def extract_currency_params(query: str) -> tuple:
    """Extract amount, from_currency, to_currency from query."""
    result = call_groq(
        [{"role": "user", "content": query}],
        system="""Extract currency conversion parameters. Reply ONLY with JSON:
{"amount": 100, "from": "USD", "to": "PKR"}
Use standard 3-letter currency codes. Default amount=1 if not specified.""",
        max_tokens=60, temp=0.1,
    )
    try:
        s, e = result.find('{'), result.rfind('}') + 1
        data = json.loads(result[s:e])
        return float(data.get('amount', 1)), data.get('from', 'USD'), data.get('to', 'PKR')
    except Exception:
        return 1.0, 'USD', 'PKR'


# ─── Memory extraction ────────────────────────────────────────────────────────

def extract_and_save_memory(user_id: str, user_message: str, ai_reply: str):
    try:
        result = call_groq(
            [{"role": "user", "content": f'User: "{user_message}"\nAssistant: "{ai_reply}"'}],
            system="""Extract facts worth remembering about the user. Reply ONLY with JSON (empty {} if nothing):
{"personal":{"name":""},"learning":{"topic":""},"interests":{"hobby":""},"goals":{"goal":""},"technical":{"language":""},"context":{"note":""}}
Omit empty keys/categories.""",
            max_tokens=300, temp=0.1,
        )
        s, e = result.find('{'), result.rfind('}') + 1
        if s != -1 and e > s:
            facts = json.loads(result[s:e])
            if facts:
                save_preferences(user_id, facts)
    except Exception:
        pass


# ─── Web search & verification ────────────────────────────────────────────────

def web_search(query: str, max_results: int = 9):
    try:
        with DDGS() as ddgs:
            return list(ddgs.text(query, max_results=max_results))
    except Exception:
        return []

def split_into_sources(results):
    size = max(1, len(results) // 3)
    return results[:size], results[size:size*2], results[size*2:]

def summarize_source(query: str, results: list, num: int) -> str:
    if not results:
        return ""
    context = "\n".join([f"- {r.get('title','')}: {r.get('body','')}" for r in results])
    return call_groq(
        [{"role": "user", "content": f"Query: {query}\n\nResults:\n{context}"}],
        system=f"You are Source {num}. Summarize in 2-3 sentences. Be factual.",
        max_tokens=250, temp=0.2,
    )

def verify_and_synthesize(query: str, summaries: list) -> dict:
    sources_text = "\n\n".join([f"SOURCE {i+1}:\n{s}" for i, s in enumerate(summaries) if s])
    result = call_groq(
        [{"role": "user", "content": f"Query: {query}\n\n{sources_text}"}],
        system="""Compare 3 source summaries. Reply ONLY with JSON:
{"verified_answer":"...","confidence":"High/Medium/Low","confidence_reason":"...","agreements":["..."],"conflicts":["..."],"verification_status":"Verified/Partially Verified/Unverified"}""",
        max_tokens=600, temp=0.2,
    )
    try:
        s, e = result.find('{'), result.rfind('}') + 1
        if s != -1 and e > s:
            return json.loads(result[s:e])
    except Exception:
        pass
    return {"verified_answer": summaries[0] if summaries else "", "confidence": "Low",
            "confidence_reason": "", "agreements": [], "conflicts": [],
            "verification_status": "Unverified"}


# ─── Attachment handler ───────────────────────────────────────────────────────

def describe_attachment(attachment: dict) -> str:
    name = attachment.get("name", "file")
    atype = attachment.get("type", "file")
    b64 = attachment.get("base64", "")

    if atype == "image" and b64:
        try:
            payload = {
                "model": "meta-llama/llama-4-scout-17b-16e-instruct",
                "messages": [{"role": "user", "content": [
                    {"type": "text", "text": "Describe this image in detail."},
                    {"type": "image_url", "image_url": {"url": f"data:image/jpeg;base64,{b64}"}},
                ]}],
                "max_tokens": 512,
            }
            headers = {"Authorization": f"Bearer {GROQ_API_KEY}", "Content-Type": "application/json"}
            r = requests.post(GROQ_URL, headers=headers, data=json.dumps(payload), verify=False, timeout=30)
            if r.status_code == 200:
                return f"[Image '{name}': {r.json()['choices'][0]['message']['content']}]"
        except Exception:
            pass
        return f"[Image attached: {name}]"

    if atype == "file" and b64:
        try:
            raw_bytes = base64.b64decode(b64)
            lower_name = name.lower()

            # PDF: extract text with pypdf
            if lower_name.endswith(".pdf") and HAS_PYPDF:
                try:
                    reader = PdfReader(io.BytesIO(raw_bytes))
                    pages_text = []
                    for i, page in enumerate(reader.pages[:10]):  # max 10 pages
                        text = page.extract_text() or ""
                        if text.strip():
                            pages_text.append(f"[Page {i+1}]\n{text.strip()}")
                    if pages_text:
                        full_text = "\n\n".join(pages_text)
                        return f"[PDF '{name}' ({len(reader.pages)} pages):\n{full_text[:3000]}]"
                    return f"[PDF '{name}': could not extract text (scanned/image PDF)]"
                except Exception as pdf_err:
                    return f"[PDF '{name}': error reading — {pdf_err}]"

            # Plain text / code files
            content = raw_bytes.decode("utf-8", errors="replace")
            return f"[File '{name}' content:\n{content[:3000]}]"
        except Exception as e:
            return f"[File '{name}': read error — {e}]"

    return f"[Attachment: {name}]"


# ─── Routes ───────────────────────────────────────────────────────────────────

@app.route("/", methods=["GET"])
def home():
    return jsonify({"status": "AI Chatbot v5.0 — Tools + Memory + Verified Search", "version": "5.0"})


@app.route("/chat", methods=["POST"])
def chat():
    data = request.get_json()
    if not data or "messages" not in data:
        return jsonify({"error": "Missing 'messages'"}), 400

    user_id = data.get("user_id", "default_user")
    messages = data["messages"]
    attachments = data.get("attachments", [])
    if not messages:
        return jsonify({"error": "Empty messages"}), 400

    user_query = messages[-1]["content"]

    # Describe attachments and inject into query
    if attachments:
        for att in attachments:
            user_query += f"\n{describe_attachment(att)}"
        messages = messages[:-1] + [{"role": "user", "content": user_query}]

    ensure_user(user_id)
    memory_summary = get_memory_summary(user_id)
    memory_used = bool(memory_summary)
    db_history = get_recent_history(user_id, limit=20)
    context_messages = db_history if db_history else messages
    save_message(user_id, "user", user_query)

    try:
        sources = []
        verification = None
        web_search_used = False
        tool_used = None
        tool_result = None
        sum1 = sum2 = sum3 = ""

        # ── Tool detection ──────────────────────────────────────────────────
        detected_tool = detect_tool(user_query, has_attachments=bool(attachments))

        if detected_tool == "calculator":
            tool_used = "calculator"
            expr = extract_calc_expression(user_query)
            tool_result = tool_calculator(expr)

        elif detected_tool == "weather":
            tool_used = "weather"
            city = extract_weather_city(user_query)
            tool_result = tool_weather(city)

        elif detected_tool == "currency":
            tool_used = "currency"
            amount, from_cur, to_cur = extract_currency_params(user_query)
            tool_result = tool_currency(amount, from_cur, to_cur)

        elif detected_tool == "datetime":
            tool_used = "datetime"
            tool_result = tool_datetime(user_query)

        elif detected_tool == "web_search":
            web_search_used = True
            all_results = web_search(user_query, max_results=9)
            if all_results:
                s1, s2, s3 = split_into_sources(all_results)
                sum1 = summarize_source(user_query, s1, 1)
                sum2 = summarize_source(user_query, s2, 2)
                sum3 = summarize_source(user_query, s3, 3)
                verification = verify_and_synthesize(user_query, [sum1, sum2, sum3])
                sources = [
                    {"title": r.get("title", ""), "url": r.get("href", ""), "snippet": r.get("body", "")[:120]}
                    for r in all_results if r.get("href")
                ][:6]
                tool_used = "web_search"
            else:
                web_search_used = False

        # ── Generate final reply ────────────────────────────────────────────
        system = f"""You are a helpful, friendly AI assistant with tool capabilities.
{memory_summary if memory_summary else ''}
Tailor responses to what you know about the user."""

        if tool_result and tool_result.get("success"):
            tool_context = f"\n\nTool result ({tool_used}):\n{tool_result['display']}"
            reply = call_groq(
                context_messages + [{"role": "user", "content": user_query + tool_context}],
                system=system + "\n\nThe tool result above is accurate. Present it clearly and add helpful context.",
                max_tokens=512,
            )
        elif web_search_used and verification:
            base_reply = verification.get("verified_answer", "")
            reply = call_groq(
                [{"role": "user", "content": f"Verified info: {base_reply}\nUser asked: {user_query}"}],
                system=system + "\nPersonalize the verified answer. Keep it concise.",
                max_tokens=512,
            )
        elif tool_result and not tool_result.get("success"):
            reply = call_groq(context_messages, system=system + f"\n\nNote: Tool failed ({tool_result.get('error','')}). Answer from knowledge instead.")
        else:
            reply = call_groq(context_messages, system=system)

        save_message(user_id, "assistant", reply)
        extract_and_save_memory(user_id, user_query, reply)

        return jsonify({
            "reply": reply,
            "sources": sources,
            "web_search_used": web_search_used,
            "tool_used": tool_used,
            "tool_result": tool_result,
            "verification": {
                "status": verification.get("verification_status", "Unverified"),
                "confidence": verification.get("confidence", "Low"),
                "confidence_reason": verification.get("confidence_reason", ""),
                "agreements": verification.get("agreements", []),
                "conflicts": verification.get("conflicts", []),
                "source_summaries": [
                    {"source": "Source 1", "summary": sum1},
                    {"source": "Source 2", "summary": sum2},
                    {"source": "Source 3", "summary": sum3},
                ],
            } if verification else None,
            "memory_used": memory_used,
            "status": "success",
        })

    except Exception as e:
        return jsonify({"error": str(e)}), 500


@app.route("/memory/<user_id>", methods=["GET"])
def get_memory(user_id):
    prefs = get_all_preferences(user_id)
    history = get_recent_history(user_id, limit=10)
    stats = get_stats(user_id)
    return jsonify({"user_id": user_id, "preferences": prefs, "recent_history": history, "stats": stats})

@app.route("/memory/<user_id>", methods=["DELETE"])
def delete_memory(user_id):
    clear_user_memory(user_id)
    return jsonify({"message": f"Memory cleared for {user_id}"})

@app.route("/history/<user_id>", methods=["GET"])
def get_history(user_id):
    limit = int(request.args.get("limit", 30))
    history = get_recent_history(user_id, limit=limit)
    return jsonify({"user_id": user_id, "history": history, "count": len(history)})

@app.route("/health", methods=["GET"])
def health():
    return jsonify({"status": "healthy", "version": "5.0", "tools": list(TOOLS.keys())})

if __name__ == "__main__":
    print("=" * 55)
    print("  AI Chatbot v5.0 — Tools + Memory + Verified Search")
    print("  Tools: Calculator | Weather | Currency | DateTime")
    print("         Web Search | Document Reader")
    print("  Running on http://localhost:5000")
    print("=" * 55)
    app.run(debug=True, host="0.0.0.0", port=5000)
