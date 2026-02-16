# Discord Bot

A feature-rich Discord bot built with Python and discord.py, including moderation tools, user interaction commands, an economy system, music playback, and automatic moderation.

## Features

### User Interaction
- `!hello` — Personal greeting
- `!ping` — Bot latency
- `!info` — Server information
- `!userinfo @user` — User details (join date, roles, etc.)
- `!poll "Question" "Opt1" "Opt2"` — Reaction-based polls (up to 10 options)
- `!quote` — Random famous quote
- `!weather <city>` — Weather info via OpenWeatherMap
- `!meme` — Random meme from Reddit
- `!chat <message>` — Pattern-matching chat responses
- `!help` — Categorised command list

### Moderation (requires permissions)
- `!kick @user [reason]` — Kick a member
- `!ban @user [reason]` — Ban a member
- `!unban <user_id>` — Unban by ID
- `!mute @user <minutes> [reason]` — Timed mute
- `!unmute @user` — Remove mute
- `!warn @user [reason]` — Issue a warning (persisted in SQLite)
- `!warnings [@user]` — View warnings
- `!clearwarnings @user` — Clear all warnings
- `!clear <N>` — Purge N messages
- `!slowmode <seconds>` — Set channel slowmode

### Auto-Moderation
- Bad word filtering (configurable word list)
- Spam detection (repeated messages within a time window)
- Excessive mention detection with auto-mute

### Role Management
- `!addrole @user <role_name>` — Add a role
- `!removerole @user <role_name>` — Remove a role

### Fun
- `!roll [NdS]` — Roll dice (e.g. `!roll 2d6`)
- `!coinflip` — Flip a coin

### Economy
- `!balance` — Check point balance
- `!daily` — Claim daily reward (once per 24h)

### Music
- `!play <url>` — Play audio from a URL (YouTube, etc.)
- `!pause` — Pause playback
- `!resume` — Resume playback
- `!stop` — Stop and disconnect

## Setup

### Prerequisites
- Python 3.10+
- ffmpeg (for music playback): `sudo apt install ffmpeg` or `brew install ffmpeg`

### Installation

```bash
# Clone the repository
git clone <repo-url> && cd <repo-dir>

# Create a virtual environment
python -m venv venv
source venv/bin/activate  # Linux/macOS
# venv\Scripts\activate   # Windows

# Install dependencies
pip install -r requirements.txt
```

### Configuration

1. Copy the example environment file:
   ```bash
   cp .env.example .env
   ```

2. Edit `.env` and fill in your values:
   - `DISCORD_TOKEN` — **Required.** Get one from the [Discord Developer Portal](https://discord.com/developers/applications).
   - `OPENWEATHER_API_KEY` — Required for `!weather`. Free tier at [OpenWeatherMap](https://openweathermap.org/api).
   - Other settings are optional and have sensible defaults.

3. **Bot permissions:** When generating an invite link, ensure the bot has these permissions:
   - Send Messages, Embed Links, Add Reactions, Manage Messages
   - Kick Members, Ban Members, Manage Roles, Manage Channels
   - Connect, Speak (for music)

4. **Intents:** Enable **all privileged intents** (Presence, Server Members, Message Content) in the Developer Portal under your application's Bot settings.

### Running

```bash
python bot.py
```

### Customisation

- **Bad word filter:** Edit `BAD_WORDS` in `config.py`.
- **Chat responses:** Edit `CHAT_PATTERNS` in `config.py`.
- **Quotes:** Edit `QUOTES` in `config.py`.
- **Spam thresholds, mute durations, economy rewards:** All configurable in `config.py`.

## Project Structure

```
.
├── bot.py              # Main bot: events, commands, auto-moderation
├── config.py           # Configuration loaded from .env
├── database.py         # SQLite persistence (warnings, economy, mutes)
├── requirements.txt    # Python dependencies
├── .env.example        # Template for environment variables
├── .gitignore          # Git ignore rules
└── README.md           # This file
```

## Data Storage

The bot uses SQLite (`bot_data.db`, auto-created at first run) for:
- User warnings with moderator and reason tracking
- Economy balances and daily claim cooldowns
- Active mute tracking with expiry times
