"""
Database module using SQLite for persistent storage.
Handles warnings, economy data, and mute tracking.
"""

import sqlite3
import time
from contextlib import contextmanager
from config import DATABASE_PATH


class Database:
    """SQLite database manager for bot persistent data."""

    def __init__(self, db_path: str = DATABASE_PATH):
        self.db_path = db_path
        self._create_tables()

    @contextmanager
    def _get_connection(self):
        """Context manager for database connections."""
        conn = sqlite3.connect(self.db_path)
        conn.row_factory = sqlite3.Row
        try:
            yield conn
            conn.commit()
        except sqlite3.Error:
            conn.rollback()
            raise
        finally:
            conn.close()

    def _create_tables(self):
        """Initialize all database tables."""
        with self._get_connection() as conn:
            cursor = conn.cursor()

            # Warnings table
            cursor.execute("""
                CREATE TABLE IF NOT EXISTS warnings (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    guild_id INTEGER NOT NULL,
                    user_id INTEGER NOT NULL,
                    moderator_id INTEGER NOT NULL,
                    reason TEXT NOT NULL,
                    timestamp REAL NOT NULL
                )
            """)

            # Economy table
            cursor.execute("""
                CREATE TABLE IF NOT EXISTS economy (
                    guild_id INTEGER NOT NULL,
                    user_id INTEGER NOT NULL,
                    balance INTEGER NOT NULL DEFAULT 0,
                    last_daily REAL NOT NULL DEFAULT 0,
                    PRIMARY KEY (guild_id, user_id)
                )
            """)

            # Active mutes table
            cursor.execute("""
                CREATE TABLE IF NOT EXISTS mutes (
                    guild_id INTEGER NOT NULL,
                    user_id INTEGER NOT NULL,
                    unmute_at REAL NOT NULL,
                    PRIMARY KEY (guild_id, user_id)
                )
            """)

    # ----- Warning Methods -----

    def add_warning(self, guild_id: int, user_id: int, moderator_id: int, reason: str):
        """Record a warning for a user."""
        with self._get_connection() as conn:
            conn.execute(
                "INSERT INTO warnings (guild_id, user_id, moderator_id, reason, timestamp) "
                "VALUES (?, ?, ?, ?, ?)",
                (guild_id, user_id, moderator_id, reason, time.time()),
            )

    def get_warnings(self, guild_id: int, user_id: int) -> list[dict]:
        """Retrieve all warnings for a user in a guild."""
        with self._get_connection() as conn:
            rows = conn.execute(
                "SELECT * FROM warnings WHERE guild_id = ? AND user_id = ? ORDER BY timestamp DESC",
                (guild_id, user_id),
            ).fetchall()
            return [dict(row) for row in rows]

    def get_warning_count(self, guild_id: int, user_id: int) -> int:
        """Get the total number of warnings for a user."""
        with self._get_connection() as conn:
            row = conn.execute(
                "SELECT COUNT(*) as cnt FROM warnings WHERE guild_id = ? AND user_id = ?",
                (guild_id, user_id),
            ).fetchone()
            return row["cnt"]

    def clear_warnings(self, guild_id: int, user_id: int):
        """Remove all warnings for a user."""
        with self._get_connection() as conn:
            conn.execute(
                "DELETE FROM warnings WHERE guild_id = ? AND user_id = ?",
                (guild_id, user_id),
            )

    # ----- Economy Methods -----

    def get_balance(self, guild_id: int, user_id: int) -> int:
        """Get a user's current balance, creating an entry if needed."""
        with self._get_connection() as conn:
            row = conn.execute(
                "SELECT balance FROM economy WHERE guild_id = ? AND user_id = ?",
                (guild_id, user_id),
            ).fetchone()
            if row is None:
                conn.execute(
                    "INSERT INTO economy (guild_id, user_id, balance, last_daily) VALUES (?, ?, 0, 0)",
                    (guild_id, user_id),
                )
                return 0
            return row["balance"]

    def add_balance(self, guild_id: int, user_id: int, amount: int):
        """Add (or subtract) from a user's balance."""
        # Ensure the row exists first
        self.get_balance(guild_id, user_id)
        with self._get_connection() as conn:
            conn.execute(
                "UPDATE economy SET balance = balance + ? WHERE guild_id = ? AND user_id = ?",
                (amount, guild_id, user_id),
            )

    def claim_daily(self, guild_id: int, user_id: int, reward: int) -> tuple[bool, int]:
        """
        Attempt to claim daily reward.
        Returns (success: bool, seconds_remaining: int).
        """
        now = time.time()
        # Ensure row exists
        self.get_balance(guild_id, user_id)

        with self._get_connection() as conn:
            row = conn.execute(
                "SELECT last_daily FROM economy WHERE guild_id = ? AND user_id = ?",
                (guild_id, user_id),
            ).fetchone()

            last_daily = row["last_daily"]
            cooldown = 86400  # 24 hours in seconds
            elapsed = now - last_daily

            if elapsed < cooldown:
                remaining = int(cooldown - elapsed)
                return False, remaining

            conn.execute(
                "UPDATE economy SET balance = balance + ?, last_daily = ? "
                "WHERE guild_id = ? AND user_id = ?",
                (reward, now, guild_id, user_id),
            )
            return True, 0

    # ----- Mute Methods -----

    def add_mute(self, guild_id: int, user_id: int, unmute_at: float):
        """Record an active mute."""
        with self._get_connection() as conn:
            conn.execute(
                "INSERT OR REPLACE INTO mutes (guild_id, user_id, unmute_at) VALUES (?, ?, ?)",
                (guild_id, user_id, unmute_at),
            )

    def remove_mute(self, guild_id: int, user_id: int):
        """Remove a mute record."""
        with self._get_connection() as conn:
            conn.execute(
                "DELETE FROM mutes WHERE guild_id = ? AND user_id = ?",
                (guild_id, user_id),
            )

    def get_expired_mutes(self) -> list[dict]:
        """Get all mutes that have expired."""
        now = time.time()
        with self._get_connection() as conn:
            rows = conn.execute(
                "SELECT * FROM mutes WHERE unmute_at <= ?", (now,)
            ).fetchall()
            return [dict(row) for row in rows]
