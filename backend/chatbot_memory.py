"""SQLite memory layer for the chatbot."""
import sqlite3
import json
import os
from datetime import datetime

DB_PATH = os.path.join(os.path.dirname(__file__), "chatbot_memory.db")

def get_conn():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn

def init_db():
    conn = get_conn()
    c = conn.cursor()

    # Users table
    c.execute("""
        CREATE TABLE IF NOT EXISTS users (
            user_id TEXT PRIMARY KEY,
            created_at TEXT DEFAULT CURRENT_TIMESTAMP,
            last_seen TEXT DEFAULT CURRENT_TIMESTAMP
        )
    """)

    # Chat history
    c.execute("""
        CREATE TABLE IF NOT EXISTS chat_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            timestamp TEXT DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (user_id) REFERENCES users(user_id)
        )
    """)

    # User preferences / memory facts
    c.execute("""
        CREATE TABLE IF NOT EXISTS preferences (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            category TEXT NOT NULL,
            key TEXT NOT NULL,
            value TEXT NOT NULL,
            updated_at TEXT DEFAULT CURRENT_TIMESTAMP,
            UNIQUE(user_id, category, key) ON CONFLICT REPLACE,
            FOREIGN KEY (user_id) REFERENCES users(user_id)
        )
    """)

    conn.commit()
    conn.close()

def ensure_user(user_id: str):
    conn = get_conn()
    conn.execute("""
        INSERT OR IGNORE INTO users (user_id) VALUES (?)
    """, (user_id,))
    conn.execute("""
        UPDATE users SET last_seen = CURRENT_TIMESTAMP WHERE user_id = ?
    """, (user_id,))
    conn.commit()
    conn.close()

def save_message(user_id: str, role: str, content: str):
    conn = get_conn()
    conn.execute("""
        INSERT INTO chat_history (user_id, role, content) VALUES (?, ?, ?)
    """, (user_id, role, content))
    conn.commit()
    conn.close()

def get_recent_history(user_id: str, limit: int = 20) -> list:
    conn = get_conn()
    rows = conn.execute("""
        SELECT role, content FROM chat_history
        WHERE user_id = ? ORDER BY id DESC LIMIT ?
    """, (user_id, limit)).fetchall()
    conn.close()
    return [{"role": r["role"], "content": r["content"]} for r in reversed(rows)]

def save_preferences(user_id: str, preferences: dict):
    """Save extracted preferences. preferences = {category: {key: value}}"""
    conn = get_conn()
    for category, items in preferences.items():
        for key, value in items.items():
            conn.execute("""
                INSERT OR REPLACE INTO preferences (user_id, category, key, value, updated_at)
                VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)
            """, (user_id, category, key, str(value)))
    conn.commit()
    conn.close()

def get_all_preferences(user_id: str) -> dict:
    conn = get_conn()
    rows = conn.execute("""
        SELECT category, key, value FROM preferences WHERE user_id = ?
        ORDER BY category, updated_at DESC
    """, (user_id,)).fetchall()
    conn.close()
    result = {}
    for r in rows:
        result.setdefault(r["category"], {})[r["key"]] = r["value"]
    return result

def get_memory_summary(user_id: str) -> str:
    """Build a memory context string for the AI system prompt."""
    prefs = get_all_preferences(user_id)
    if not prefs:
        return ""
    lines = ["[USER MEMORY — use this to personalize your responses]"]
    for category, items in prefs.items():
        lines.append(f"\n{category.upper()}:")
        for k, v in items.items():
            lines.append(f"  • {k}: {v}")
    return "\n".join(lines)

def clear_user_memory(user_id: str):
    conn = get_conn()
    conn.execute("DELETE FROM chat_history WHERE user_id = ?", (user_id,))
    conn.execute("DELETE FROM preferences WHERE user_id = ?", (user_id,))
    conn.commit()
    conn.close()

def get_stats(user_id: str) -> dict:
    conn = get_conn()
    total_msgs = conn.execute(
        "SELECT COUNT(*) as c FROM chat_history WHERE user_id = ?", (user_id,)
    ).fetchone()["c"]
    total_prefs = conn.execute(
        "SELECT COUNT(*) as c FROM preferences WHERE user_id = ?", (user_id,)
    ).fetchone()["c"]
    conn.close()
    return {"total_messages": total_msgs, "saved_facts": total_prefs}

# Initialize on import
init_db()
