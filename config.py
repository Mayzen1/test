"""
Configuration module for the Discord bot.
Loads settings from environment variables with sensible defaults.
"""

import os
from dotenv import load_dotenv

load_dotenv()

# ----- Core Bot Settings -----
DISCORD_TOKEN = os.getenv("DISCORD_TOKEN", "")
BOT_PREFIX = os.getenv("BOT_PREFIX", "!")

# ----- API Keys -----
OPENWEATHER_API_KEY = os.getenv("OPENWEATHER_API_KEY", "")
REDDIT_CLIENT_ID = os.getenv("REDDIT_CLIENT_ID", "")
REDDIT_CLIENT_SECRET = os.getenv("REDDIT_CLIENT_SECRET", "")
REDDIT_USER_AGENT = os.getenv("REDDIT_USER_AGENT", "discord-bot:v1.0")

# ----- Channel Names -----
LOG_CHANNEL_NAME = os.getenv("LOG_CHANNEL_NAME", "bot-logs")
WELCOME_CHANNEL_NAME = os.getenv("WELCOME_CHANNEL_NAME", "welcome")

# ----- Moderation Settings -----
BAD_WORDS = [
    "badword1", "badword2", "badword3",  # Replace with actual words to filter
]
SPAM_THRESHOLD = 5          # Messages within the window to count as spam
SPAM_WINDOW_SECONDS = 5     # Time window for spam detection
MAX_MENTIONS = 5            # Auto-mute if a message exceeds this many mentions
AUTO_MUTE_DURATION = 10     # Minutes to auto-mute for spam/mention abuse

# ----- Economy Settings -----
DAILY_REWARD = 100
STARTING_BALANCE = 0

# ----- Quotes List -----
QUOTES = [
    "The only way to do great work is to love what you do. - Steve Jobs",
    "Innovation distinguishes between a leader and a follower. - Steve Jobs",
    "Life is what happens when you're busy making other plans. - John Lennon",
    "The future belongs to those who believe in the beauty of their dreams. - Eleanor Roosevelt",
    "It is during our darkest moments that we must focus to see the light. - Aristotle",
    "The greatest glory in living lies not in never falling, but in rising every time we fall. - Nelson Mandela",
    "In the middle of every difficulty lies opportunity. - Albert Einstein",
    "Do what you can, with what you have, where you are. - Theodore Roosevelt",
    "Be yourself; everyone else is already taken. - Oscar Wilde",
    "Two things are infinite: the universe and human stupidity; and I'm not sure about the universe. - Albert Einstein",
    "So many books, so little time. - Frank Zappa",
    "A room without books is like a body without a soul. - Marcus Tullius Cicero",
    "You only live once, but if you do it right, once is enough. - Mae West",
    "Be the change that you wish to see in the world. - Mahatma Gandhi",
    "If you tell the truth, you don't have to remember anything. - Mark Twain",
]

# ----- Chat Response Patterns -----
CHAT_PATTERNS = {
    "hello": "Hey there! How's it going?",
    "hi": "Hi! What's up?",
    "how are you": "I'm just a bot, but I'm running smoothly! Thanks for asking.",
    "bye": "Goodbye! See you later!",
    "thanks": "You're welcome!",
    "thank you": "No problem at all!",
    "help me": "Sure! Try `!help` to see all my commands.",
    "who are you": "I'm your friendly Discord bot! Use `!help` to see what I can do.",
    "what can you do": "Lots of things! Try `!help` for a full list of commands.",
    "joke": "Why do programmers prefer dark mode? Because light attracts bugs!",
    "love": "Aww, I appreciate you too!",
}

# ----- Database Path -----
DATABASE_PATH = "bot_data.db"
