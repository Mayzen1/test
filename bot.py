#!/usr/bin/env python3
"""
Discord Bot - A feature-rich bot with moderation, user interaction,
economy, music, and auto-moderation capabilities.

Run with: python bot.py
"""

import asyncio
import datetime
import logging
import random
import re
import time
from collections import defaultdict

import aiohttp
import discord
from discord.ext import commands, tasks

import config
from database import Database

# ---------------------------------------------------------------------------
# Logging setup
# ---------------------------------------------------------------------------
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    handlers=[
        logging.FileHandler("bot.log", encoding="utf-8"),
        logging.StreamHandler(),
    ],
)
logger = logging.getLogger("discord_bot")

# ---------------------------------------------------------------------------
# Bot initialization
# ---------------------------------------------------------------------------
intents = discord.Intents.all()
bot = commands.Bot(command_prefix=config.BOT_PREFIX, intents=intents, help_command=None)
db = Database()

# Spam tracking: {guild_id: {user_id: [(timestamp, content), ...]}}
spam_tracker: dict[int, dict[int, list[tuple[float, str]]]] = defaultdict(
    lambda: defaultdict(list)
)


# ===================================================================
#  HELPER UTILITIES
# ===================================================================

async def get_log_channel(guild: discord.Guild) -> discord.TextChannel | None:
    """Find the designated logging channel in a guild."""
    return discord.utils.get(guild.text_channels, name=config.LOG_CHANNEL_NAME)


async def log_action(guild: discord.Guild, embed: discord.Embed):
    """Send a moderation/logging embed to the log channel."""
    channel = await get_log_channel(guild)
    if channel:
        try:
            await channel.send(embed=embed)
        except discord.Forbidden:
            logger.warning("Missing permissions to send to log channel in %s", guild.name)


def format_timedelta(seconds: int) -> str:
    """Convert seconds into a human-readable string like '2h 15m 30s'."""
    hours, remainder = divmod(seconds, 3600)
    minutes, secs = divmod(remainder, 60)
    parts = []
    if hours:
        parts.append(f"{hours}h")
    if minutes:
        parts.append(f"{minutes}m")
    parts.append(f"{secs}s")
    return " ".join(parts)


def mod_embed(title: str, description: str, color: discord.Color = discord.Color.orange()) -> discord.Embed:
    """Create a standardised moderation embed."""
    embed = discord.Embed(title=title, description=description, color=color)
    embed.timestamp = datetime.datetime.now(datetime.timezone.utc)
    return embed


# ===================================================================
#  EVENTS
# ===================================================================

@bot.event
async def on_ready():
    """Fires when the bot has connected and is ready."""
    logger.info("Bot online as %s (ID: %s)", bot.user, bot.user.id)
    logger.info("Connected to %d guild(s)", len(bot.guilds))
    await bot.change_presence(
        activity=discord.Activity(type=discord.ActivityType.watching, name=f"{config.BOT_PREFIX}help")
    )
    check_mutes.start()  # noqa: F841 — task reference kept internally by discord.py


@bot.event
async def on_member_join(member: discord.Member):
    """Welcome new members in the configured welcome channel."""
    channel = discord.utils.get(member.guild.text_channels, name=config.WELCOME_CHANNEL_NAME)
    if channel:
        embed = discord.Embed(
            title="Welcome!",
            description=(
                f"Welcome to **{member.guild.name}**, {member.mention}!\n"
                f"You are member #{member.guild.member_count}.\n"
                f"Check out the rules and enjoy your stay!"
            ),
            color=discord.Color.green(),
        )
        embed.set_thumbnail(url=member.display_avatar.url)
        embed.timestamp = datetime.datetime.now(datetime.timezone.utc)
        try:
            await channel.send(embed=embed)
        except discord.Forbidden:
            logger.warning("Cannot send welcome message in %s", member.guild.name)

    # Log the join
    log_embed = mod_embed(
        "Member Joined",
        f"{member.mention} ({member}) joined the server.",
        discord.Color.green(),
    )
    await log_action(member.guild, log_embed)


@bot.event
async def on_member_remove(member: discord.Member):
    """Log when a member leaves the server."""
    log_embed = mod_embed(
        "Member Left",
        f"**{member}** (ID: {member.id}) left the server.",
        discord.Color.dark_grey(),
    )
    await log_action(member.guild, log_embed)


@bot.event
async def on_command_error(ctx: commands.Context, error: commands.CommandError):
    """Global error handler for commands."""
    if isinstance(error, commands.CommandNotFound):
        return  # Silently ignore unknown commands
    if isinstance(error, commands.MissingPermissions):
        await ctx.send("You don't have permission to use this command.")
    elif isinstance(error, commands.MissingRequiredArgument):
        await ctx.send(f"Missing argument: `{error.param.name}`. Use `{config.BOT_PREFIX}help` for usage info.")
    elif isinstance(error, commands.CommandOnCooldown):
        await ctx.send(f"Command on cooldown. Try again in {error.retry_after:.1f}s.")
    elif isinstance(error, commands.BotMissingPermissions):
        await ctx.send("I don't have the required permissions to do that.")
    elif isinstance(error, commands.BadArgument):
        await ctx.send(f"Invalid argument. Use `{config.BOT_PREFIX}help` for usage info.")
    else:
        logger.error("Unhandled command error in %s: %s", ctx.command, error, exc_info=error)
        await ctx.send("An unexpected error occurred. The issue has been logged.")


# ===================================================================
#  AUTO-MODERATION (runs inside on_message)
# ===================================================================

async def auto_moderate(message: discord.Message) -> bool:
    """
    Run auto-moderation checks on a message.
    Returns True if the message was deleted (and processing should stop).
    """
    if message.author.bot or not message.guild:
        return False

    # Skip if the author has Manage Messages (moderators)
    if message.channel.permissions_for(message.author).manage_messages:
        return False

    guild_id = message.guild.id
    user_id = message.author.id

    # --- Bad word filter ---
    content_lower = message.content.lower()
    for word in config.BAD_WORDS:
        if word and word in content_lower:
            try:
                await message.delete()
                await message.channel.send(
                    f"{message.author.mention}, that language is not allowed here.",
                    delete_after=5,
                )
            except discord.Forbidden:
                pass
            log_embed = mod_embed(
                "Auto-Mod: Bad Word",
                f"Deleted message from {message.author.mention} in {message.channel.mention}.\n"
                f"Content: ||{message.content[:200]}||",
                discord.Color.red(),
            )
            await log_action(message.guild, log_embed)
            return True

    # --- Excessive mentions ---
    if len(message.mentions) + len(message.role_mentions) > config.MAX_MENTIONS:
        try:
            await message.delete()
            await message.channel.send(
                f"{message.author.mention}, too many mentions. You have been muted.",
                delete_after=5,
            )
        except discord.Forbidden:
            pass
        await _apply_mute(message.guild, message.author, config.AUTO_MUTE_DURATION)
        log_embed = mod_embed(
            "Auto-Mod: Mention Spam",
            f"Muted {message.author.mention} for {config.AUTO_MUTE_DURATION}m — excessive mentions.",
            discord.Color.red(),
        )
        await log_action(message.guild, log_embed)
        return True

    # --- Spam detection (repeated messages in short window) ---
    now = time.time()
    tracker = spam_tracker[guild_id][user_id]
    tracker.append((now, message.content))
    # Prune old entries
    spam_tracker[guild_id][user_id] = [
        (t, c) for t, c in tracker if now - t < config.SPAM_WINDOW_SECONDS
    ]
    recent = spam_tracker[guild_id][user_id]

    if len(recent) >= config.SPAM_THRESHOLD:
        # Check if the content is repeated
        contents = [c for _, c in recent]
        if contents.count(message.content) >= config.SPAM_THRESHOLD:
            try:
                await message.delete()
                await message.channel.send(
                    f"{message.author.mention}, stop spamming. You have been muted.",
                    delete_after=5,
                )
            except discord.Forbidden:
                pass
            await _apply_mute(message.guild, message.author, config.AUTO_MUTE_DURATION)
            spam_tracker[guild_id][user_id] = []
            log_embed = mod_embed(
                "Auto-Mod: Spam",
                f"Muted {message.author.mention} for {config.AUTO_MUTE_DURATION}m — spam detected.",
                discord.Color.red(),
            )
            await log_action(message.guild, log_embed)
            return True

    return False


async def _get_or_create_muted_role(guild: discord.Guild) -> discord.Role:
    """Get the 'Muted' role, creating it if it doesn't exist."""
    role = discord.utils.get(guild.roles, name="Muted")
    if role is None:
        role = await guild.create_role(
            name="Muted",
            reason="Auto-created Muted role for moderation",
        )
        # Deny send_messages in all text channels
        for channel in guild.channels:
            try:
                await channel.set_permissions(role, send_messages=False, speak=False)
            except discord.Forbidden:
                pass
    return role


async def _apply_mute(guild: discord.Guild, member: discord.Member, duration_minutes: int):
    """Add the Muted role and schedule un-mute."""
    role = await _get_or_create_muted_role(guild)
    await member.add_roles(role, reason=f"Muted for {duration_minutes} minutes")
    unmute_at = time.time() + duration_minutes * 60
    db.add_mute(guild.id, member.id, unmute_at)


@bot.event
async def on_message(message: discord.Message):
    """Process every message: run auto-mod, then dispatch commands."""
    if message.author.bot:
        return

    # Auto-moderation
    deleted = await auto_moderate(message)
    if deleted:
        return

    await bot.process_commands(message)


# ===================================================================
#  BACKGROUND TASKS
# ===================================================================

@tasks.loop(seconds=30)
async def check_mutes():
    """Periodically check for expired mutes and remove them."""
    expired = db.get_expired_mutes()
    for mute in expired:
        guild = bot.get_guild(mute["guild_id"])
        if guild is None:
            db.remove_mute(mute["guild_id"], mute["user_id"])
            continue
        member = guild.get_member(mute["user_id"])
        if member:
            role = discord.utils.get(guild.roles, name="Muted")
            if role and role in member.roles:
                try:
                    await member.remove_roles(role, reason="Mute expired")
                except discord.Forbidden:
                    pass
        db.remove_mute(mute["guild_id"], mute["user_id"])


@check_mutes.before_loop
async def before_check_mutes():
    await bot.wait_until_ready()


# ===================================================================
#  HELP COMMAND
# ===================================================================

@bot.command(name="help")
@commands.cooldown(1, 5, commands.BucketType.user)
async def help_command(ctx: commands.Context, *, command_name: str = None):
    """Display categorised help or details for a specific command."""
    prefix = config.BOT_PREFIX

    if command_name:
        cmd = bot.get_command(command_name)
        if cmd is None:
            await ctx.send(f"Unknown command: `{command_name}`")
            return
        embed = discord.Embed(
            title=f"Help: {prefix}{cmd.name}",
            description=cmd.help or "No description available.",
            color=discord.Color.blurple(),
        )
        if cmd.aliases:
            embed.add_field(name="Aliases", value=", ".join(f"`{a}`" for a in cmd.aliases))
        await ctx.send(embed=embed)
        return

    embed = discord.Embed(
        title="Bot Commands",
        description=f"Use `{prefix}help <command>` for details on a specific command.",
        color=discord.Color.blurple(),
    )

    # User Interaction
    embed.add_field(
        name="User Interaction",
        value=(
            f"`{prefix}hello` - Greet you\n"
            f"`{prefix}ping` - Bot latency\n"
            f"`{prefix}info` - Server info\n"
            f"`{prefix}userinfo @user` - User details\n"
            f"`{prefix}poll` - Create a poll\n"
            f"`{prefix}quote` - Random quote\n"
            f"`{prefix}weather city` - Weather info\n"
            f"`{prefix}meme` - Random meme\n"
            f"`{prefix}chat message` - Chat with the bot\n"
        ),
        inline=False,
    )

    # Moderation
    embed.add_field(
        name="Moderation",
        value=(
            f"`{prefix}kick @user reason` - Kick a user\n"
            f"`{prefix}ban @user reason` - Ban a user\n"
            f"`{prefix}unban user_id` - Unban by ID\n"
            f"`{prefix}mute @user mins reason` - Timed mute\n"
            f"`{prefix}unmute @user` - Remove mute\n"
            f"`{prefix}warn @user reason` - Warn a user\n"
            f"`{prefix}warnings @user` - View warnings\n"
            f"`{prefix}clearwarnings @user` - Clear warnings\n"
            f"`{prefix}clear N` - Delete N messages\n"
            f"`{prefix}slowmode secs` - Set slowmode\n"
        ),
        inline=False,
    )

    # Role Management
    embed.add_field(
        name="Role Management",
        value=(
            f"`{prefix}addrole @user role` - Add a role\n"
            f"`{prefix}removerole @user role` - Remove a role\n"
        ),
        inline=False,
    )

    # Fun
    embed.add_field(
        name="Fun",
        value=(
            f"`{prefix}roll NdS` - Roll dice (e.g. 2d6)\n"
            f"`{prefix}coinflip` - Flip a coin\n"
        ),
        inline=False,
    )

    # Economy
    embed.add_field(
        name="Economy",
        value=(
            f"`{prefix}balance` - Check balance\n"
            f"`{prefix}daily` - Claim daily reward\n"
        ),
        inline=False,
    )

    # Music
    embed.add_field(
        name="Music",
        value=(
            f"`{prefix}play url` - Play audio\n"
            f"`{prefix}pause` - Pause playback\n"
            f"`{prefix}resume` - Resume playback\n"
            f"`{prefix}stop` - Stop and disconnect\n"
        ),
        inline=False,
    )

    embed.set_footer(text="Auto-moderation is always active: spam, bad words, and mention abuse are filtered.")
    await ctx.send(embed=embed)


# ===================================================================
#  USER INTERACTION COMMANDS
# ===================================================================

@bot.command(name="hello")
@commands.cooldown(1, 5, commands.BucketType.user)
async def hello(ctx: commands.Context):
    """Greets the user personally."""
    greetings = [
        f"Hey {ctx.author.display_name}! How's it going?",
        f"Hello there, {ctx.author.display_name}!",
        f"Hi {ctx.author.display_name}! Great to see you!",
        f"What's up, {ctx.author.display_name}?",
    ]
    await ctx.send(random.choice(greetings))


@bot.command(name="ping")
@commands.cooldown(1, 5, commands.BucketType.user)
async def ping(ctx: commands.Context):
    """Responds with the bot's websocket latency."""
    latency_ms = round(bot.latency * 1000)
    await ctx.send(f"Pong! Latency: **{latency_ms}ms**")


@bot.command(name="info")
@commands.cooldown(1, 10, commands.BucketType.user)
async def server_info(ctx: commands.Context):
    """Displays detailed information about the current server."""
    guild = ctx.guild
    embed = discord.Embed(title=guild.name, color=discord.Color.blue())
    if guild.icon:
        embed.set_thumbnail(url=guild.icon.url)
    embed.add_field(name="Owner", value=str(guild.owner))
    embed.add_field(name="Members", value=str(guild.member_count))
    embed.add_field(name="Text Channels", value=str(len(guild.text_channels)))
    embed.add_field(name="Voice Channels", value=str(len(guild.voice_channels)))
    embed.add_field(name="Roles", value=str(len(guild.roles)))
    embed.add_field(name="Boosts", value=str(guild.premium_subscription_count))
    embed.add_field(name="Created", value=guild.created_at.strftime("%Y-%m-%d"))
    embed.add_field(name="Verification Level", value=str(guild.verification_level).title())
    await ctx.send(embed=embed)


@bot.command(name="userinfo")
@commands.cooldown(1, 10, commands.BucketType.user)
async def user_info(ctx: commands.Context, member: discord.Member = None):
    """Shows details about a mentioned user (join date, roles, etc.)."""
    member = member or ctx.author
    roles = [r.mention for r in member.roles if r != ctx.guild.default_role]
    embed = discord.Embed(title=str(member), color=member.color)
    embed.set_thumbnail(url=member.display_avatar.url)
    embed.add_field(name="ID", value=str(member.id))
    embed.add_field(name="Nickname", value=member.nick or "None")
    embed.add_field(name="Account Created", value=member.created_at.strftime("%Y-%m-%d %H:%M"))
    embed.add_field(name="Joined Server", value=member.joined_at.strftime("%Y-%m-%d %H:%M") if member.joined_at else "Unknown")
    embed.add_field(name="Top Role", value=member.top_role.mention)
    embed.add_field(name="Roles", value=", ".join(roles) if roles else "None", inline=False)
    await ctx.send(embed=embed)


@bot.command(name="poll")
@commands.cooldown(1, 15, commands.BucketType.user)
async def poll(ctx: commands.Context, *, args: str):
    """
    Creates a poll with reactions for voting.
    Usage: !poll "Question" "Option 1" "Option 2" ...
    Supports up to 10 options.
    """
    # Parse quoted strings
    options = re.findall(r'"([^"]+)"', args)
    if len(options) < 3:
        # Fall back to space-separated: first token is question, rest are options
        parts = args.split()
        if len(parts) < 3:
            await ctx.send(f"Usage: `{config.BOT_PREFIX}poll \"Question\" \"Option 1\" \"Option 2\" ...`")
            return
        question = parts[0]
        options = [question] + parts[1:]

    question = options[0]
    choices = options[1:]
    if len(choices) < 2:
        await ctx.send("You need at least 2 options.")
        return
    if len(choices) > 10:
        await ctx.send("Maximum 10 options.")
        return

    number_emojis = ["1\u20e3", "2\u20e3", "3\u20e3", "4\u20e3", "5\u20e3",
                     "6\u20e3", "7\u20e3", "8\u20e3", "9\u20e3", "\U0001f51f"]

    description = "\n".join(f"{number_emojis[i]} {choice}" for i, choice in enumerate(choices))
    embed = discord.Embed(
        title=f"Poll: {question}",
        description=description,
        color=discord.Color.gold(),
    )
    embed.set_footer(text=f"Poll by {ctx.author.display_name}")
    message = await ctx.send(embed=embed)
    for i in range(len(choices)):
        await message.add_reaction(number_emojis[i])


@bot.command(name="quote")
@commands.cooldown(1, 5, commands.BucketType.user)
async def quote(ctx: commands.Context):
    """Sends a random famous quote."""
    await ctx.send(f"\u201c{random.choice(config.QUOTES)}\u201d")


@bot.command(name="weather")
@commands.cooldown(1, 10, commands.BucketType.user)
async def weather(ctx: commands.Context, *, city: str):
    """
    Fetches and displays weather info for a city.
    Requires a valid OpenWeatherMap API key in .env.
    """
    if not config.OPENWEATHER_API_KEY:
        await ctx.send("Weather API key is not configured.")
        return

    url = "https://api.openweathermap.org/data/2.5/weather"
    params = {
        "q": city,
        "appid": config.OPENWEATHER_API_KEY,
        "units": "metric",
    }

    async with aiohttp.ClientSession() as session:
        try:
            async with session.get(url, params=params, timeout=aiohttp.ClientTimeout(total=10)) as resp:
                if resp.status == 404:
                    await ctx.send(f"City **{city}** not found.")
                    return
                if resp.status != 200:
                    await ctx.send("Failed to fetch weather data.")
                    return
                data = await resp.json()
        except asyncio.TimeoutError:
            await ctx.send("Weather API request timed out.")
            return

    weather_desc = data["weather"][0]["description"].title()
    temp = data["main"]["temp"]
    feels_like = data["main"]["feels_like"]
    humidity = data["main"]["humidity"]
    wind = data["wind"]["speed"]

    embed = discord.Embed(
        title=f"Weather in {data['name']}, {data['sys']['country']}",
        color=discord.Color.blue(),
    )
    embed.add_field(name="Condition", value=weather_desc)
    embed.add_field(name="Temperature", value=f"{temp}\u00b0C")
    embed.add_field(name="Feels Like", value=f"{feels_like}\u00b0C")
    embed.add_field(name="Humidity", value=f"{humidity}%")
    embed.add_field(name="Wind", value=f"{wind} m/s")
    embed.set_footer(text="Data from OpenWeatherMap")
    await ctx.send(embed=embed)


@bot.command(name="meme")
@commands.cooldown(1, 10, commands.BucketType.user)
async def meme(ctx: commands.Context):
    """Sends a random meme from Reddit's meme API."""
    url = "https://meme-api.com/gimme"
    async with aiohttp.ClientSession() as session:
        try:
            async with session.get(url, timeout=aiohttp.ClientTimeout(total=10)) as resp:
                if resp.status != 200:
                    await ctx.send("Couldn't fetch a meme right now. Try again later.")
                    return
                data = await resp.json()
        except (asyncio.TimeoutError, aiohttp.ClientError):
            await ctx.send("Meme API is unavailable. Try again later.")
            return

    embed = discord.Embed(title=data.get("title", "Meme"), color=discord.Color.orange())
    embed.set_image(url=data["url"])
    embed.set_footer(text=f"r/{data.get('subreddit', 'memes')} | \u2b06 {data.get('ups', '?')}")
    await ctx.send(embed=embed)


@bot.command(name="chat")
@commands.cooldown(1, 3, commands.BucketType.user)
async def chat(ctx: commands.Context, *, message: str):
    """
    A simple pattern-matching chat system.
    The bot responds based on keywords in your message.
    """
    message_lower = message.lower().strip()

    # Check for pattern matches
    for pattern, response in config.CHAT_PATTERNS.items():
        if pattern in message_lower:
            await ctx.send(response)
            return

    # Default responses when no pattern matches
    fallback_responses = [
        f"Interesting, {ctx.author.display_name}. Tell me more!",
        "Hmm, I'm not sure what to say to that.",
        "That's a thought! What else is on your mind?",
        "I'm still learning. Could you rephrase that?",
        f"You said: *{message}* — and I think that's neat!",
    ]
    await ctx.send(random.choice(fallback_responses))


# ===================================================================
#  MODERATION COMMANDS
# ===================================================================

@bot.command(name="kick")
@commands.has_permissions(kick_members=True)
@commands.bot_has_permissions(kick_members=True)
@commands.cooldown(1, 5, commands.BucketType.user)
async def kick(ctx: commands.Context, member: discord.Member, *, reason: str = "No reason provided"):
    """
    Kicks a user from the server.
    Requires: Kick Members permission.
    """
    if member == ctx.author:
        await ctx.send("You cannot kick yourself.")
        return
    if member.top_role >= ctx.author.top_role:
        await ctx.send("You cannot kick someone with an equal or higher role.")
        return

    await member.kick(reason=f"{ctx.author}: {reason}")
    await ctx.send(f"**{member}** has been kicked. Reason: {reason}")

    log_embed = mod_embed(
        "Member Kicked",
        f"**User:** {member.mention} ({member.id})\n"
        f"**Moderator:** {ctx.author.mention}\n"
        f"**Reason:** {reason}",
        discord.Color.orange(),
    )
    await log_action(ctx.guild, log_embed)


@bot.command(name="ban")
@commands.has_permissions(ban_members=True)
@commands.bot_has_permissions(ban_members=True)
@commands.cooldown(1, 5, commands.BucketType.user)
async def ban(ctx: commands.Context, member: discord.Member, *, reason: str = "No reason provided"):
    """
    Bans a user from the server.
    Requires: Ban Members permission.
    """
    if member == ctx.author:
        await ctx.send("You cannot ban yourself.")
        return
    if member.top_role >= ctx.author.top_role:
        await ctx.send("You cannot ban someone with an equal or higher role.")
        return

    await member.ban(reason=f"{ctx.author}: {reason}")
    await ctx.send(f"**{member}** has been banned. Reason: {reason}")

    log_embed = mod_embed(
        "Member Banned",
        f"**User:** {member.mention} ({member.id})\n"
        f"**Moderator:** {ctx.author.mention}\n"
        f"**Reason:** {reason}",
        discord.Color.red(),
    )
    await log_action(ctx.guild, log_embed)


@bot.command(name="unban")
@commands.has_permissions(ban_members=True)
@commands.cooldown(1, 5, commands.BucketType.user)
async def unban(ctx: commands.Context, user_id: int):
    """
    Unbans a user by their Discord ID.
    Requires: Ban Members permission.
    """
    try:
        user = await bot.fetch_user(user_id)
        await ctx.guild.unban(user, reason=f"Unbanned by {ctx.author}")
        await ctx.send(f"**{user}** has been unbanned.")

        log_embed = mod_embed(
            "Member Unbanned",
            f"**User:** {user} ({user.id})\n**Moderator:** {ctx.author.mention}",
            discord.Color.green(),
        )
        await log_action(ctx.guild, log_embed)
    except discord.NotFound:
        await ctx.send("User not found or not banned.")
    except discord.HTTPException as e:
        await ctx.send(f"Failed to unban: {e}")


@bot.command(name="mute")
@commands.has_permissions(manage_roles=True)
@commands.bot_has_permissions(manage_roles=True)
@commands.cooldown(1, 5, commands.BucketType.user)
async def mute(ctx: commands.Context, member: discord.Member, duration: int, *, reason: str = "No reason provided"):
    """
    Mutes a user for a specified number of minutes.
    Usage: !mute @user <minutes> [reason]
    Requires: Manage Roles permission.
    """
    if member == ctx.author:
        await ctx.send("You cannot mute yourself.")
        return
    if member.top_role >= ctx.author.top_role:
        await ctx.send("You cannot mute someone with an equal or higher role.")
        return
    if duration < 1 or duration > 10080:  # Max 7 days
        await ctx.send("Duration must be between 1 and 10080 minutes (7 days).")
        return

    await _apply_mute(ctx.guild, member, duration)
    await ctx.send(f"**{member}** has been muted for {duration} minute(s). Reason: {reason}")

    log_embed = mod_embed(
        "Member Muted",
        f"**User:** {member.mention} ({member.id})\n"
        f"**Duration:** {duration} minutes\n"
        f"**Moderator:** {ctx.author.mention}\n"
        f"**Reason:** {reason}",
        discord.Color.orange(),
    )
    await log_action(ctx.guild, log_embed)


@bot.command(name="unmute")
@commands.has_permissions(manage_roles=True)
@commands.bot_has_permissions(manage_roles=True)
@commands.cooldown(1, 5, commands.BucketType.user)
async def unmute(ctx: commands.Context, member: discord.Member):
    """
    Removes the Muted role from a user.
    Requires: Manage Roles permission.
    """
    role = discord.utils.get(ctx.guild.roles, name="Muted")
    if role is None or role not in member.roles:
        await ctx.send(f"**{member}** is not muted.")
        return

    await member.remove_roles(role, reason=f"Unmuted by {ctx.author}")
    db.remove_mute(ctx.guild.id, member.id)
    await ctx.send(f"**{member}** has been unmuted.")

    log_embed = mod_embed(
        "Member Unmuted",
        f"**User:** {member.mention}\n**Moderator:** {ctx.author.mention}",
        discord.Color.green(),
    )
    await log_action(ctx.guild, log_embed)


@bot.command(name="warn")
@commands.has_permissions(manage_messages=True)
@commands.cooldown(1, 5, commands.BucketType.user)
async def warn(ctx: commands.Context, member: discord.Member, *, reason: str = "No reason provided"):
    """
    Issues a warning to a user. Warnings are stored in the database.
    Requires: Manage Messages permission.
    """
    if member.bot:
        await ctx.send("You cannot warn a bot.")
        return

    db.add_warning(ctx.guild.id, member.id, ctx.author.id, reason)
    count = db.get_warning_count(ctx.guild.id, member.id)
    await ctx.send(f"**{member}** has been warned. Reason: {reason}\nTotal warnings: **{count}**")

    log_embed = mod_embed(
        "Member Warned",
        f"**User:** {member.mention} ({member.id})\n"
        f"**Moderator:** {ctx.author.mention}\n"
        f"**Reason:** {reason}\n"
        f"**Total Warnings:** {count}",
        discord.Color.gold(),
    )
    await log_action(ctx.guild, log_embed)


@bot.command(name="warnings")
@commands.cooldown(1, 10, commands.BucketType.user)
async def warnings(ctx: commands.Context, member: discord.Member = None):
    """
    Displays all warnings for a user.
    If no user is mentioned, shows your own warnings.
    """
    member = member or ctx.author
    warns = db.get_warnings(ctx.guild.id, member.id)

    if not warns:
        await ctx.send(f"**{member}** has no warnings.")
        return

    embed = discord.Embed(
        title=f"Warnings for {member}",
        description=f"Total: **{len(warns)}**",
        color=discord.Color.gold(),
    )
    for i, w in enumerate(warns[:10], 1):  # Show latest 10
        moderator = ctx.guild.get_member(w["moderator_id"])
        mod_name = str(moderator) if moderator else f"ID: {w['moderator_id']}"
        ts = datetime.datetime.fromtimestamp(w["timestamp"], tz=datetime.timezone.utc)
        embed.add_field(
            name=f"#{i} — {ts.strftime('%Y-%m-%d %H:%M')} UTC",
            value=f"**Reason:** {w['reason']}\n**By:** {mod_name}",
            inline=False,
        )
    await ctx.send(embed=embed)


@bot.command(name="clearwarnings")
@commands.has_permissions(manage_messages=True)
@commands.cooldown(1, 10, commands.BucketType.user)
async def clear_warnings(ctx: commands.Context, member: discord.Member):
    """
    Clears all warnings for a user.
    Requires: Manage Messages permission.
    """
    db.clear_warnings(ctx.guild.id, member.id)
    await ctx.send(f"All warnings for **{member}** have been cleared.")


@bot.command(name="clear")
@commands.has_permissions(manage_messages=True)
@commands.bot_has_permissions(manage_messages=True)
@commands.cooldown(1, 10, commands.BucketType.user)
async def clear(ctx: commands.Context, amount: int):
    """
    Deletes the last N messages in the channel (1-100).
    Requires: Manage Messages permission.
    """
    if amount < 1 or amount > 100:
        await ctx.send("Specify a number between 1 and 100.")
        return

    deleted = await ctx.channel.purge(limit=amount + 1)  # +1 for the command message
    msg = await ctx.send(f"Deleted **{len(deleted) - 1}** messages.", delete_after=3)

    log_embed = mod_embed(
        "Messages Cleared",
        f"**Channel:** {ctx.channel.mention}\n"
        f"**Count:** {len(deleted) - 1}\n"
        f"**Moderator:** {ctx.author.mention}",
        discord.Color.dark_teal(),
    )
    await log_action(ctx.guild, log_embed)


@bot.command(name="slowmode")
@commands.has_permissions(manage_channels=True)
@commands.bot_has_permissions(manage_channels=True)
@commands.cooldown(1, 10, commands.BucketType.user)
async def slowmode(ctx: commands.Context, seconds: int):
    """
    Sets the slowmode delay for the current channel (0 to disable, max 21600).
    Requires: Manage Channels permission.
    """
    if seconds < 0 or seconds > 21600:
        await ctx.send("Slowmode must be between 0 and 21600 seconds (6 hours).")
        return

    await ctx.channel.edit(slowmode_delay=seconds)
    if seconds == 0:
        await ctx.send("Slowmode has been disabled.")
    else:
        await ctx.send(f"Slowmode set to **{seconds}** seconds.")


# ===================================================================
#  ROLE MANAGEMENT
# ===================================================================

@bot.command(name="addrole")
@commands.has_permissions(manage_roles=True)
@commands.bot_has_permissions(manage_roles=True)
@commands.cooldown(1, 5, commands.BucketType.user)
async def add_role(ctx: commands.Context, member: discord.Member, *, role_name: str):
    """
    Adds a role to a user by role name.
    Requires: Manage Roles permission.
    """
    role = discord.utils.get(ctx.guild.roles, name=role_name)
    if role is None:
        await ctx.send(f"Role `{role_name}` not found.")
        return
    if role >= ctx.guild.me.top_role:
        await ctx.send("I cannot assign a role that is higher than or equal to my top role.")
        return
    if role in member.roles:
        await ctx.send(f"**{member}** already has the `{role_name}` role.")
        return

    await member.add_roles(role, reason=f"Added by {ctx.author}")
    await ctx.send(f"Added role `{role_name}` to **{member}**.")


@bot.command(name="removerole")
@commands.has_permissions(manage_roles=True)
@commands.bot_has_permissions(manage_roles=True)
@commands.cooldown(1, 5, commands.BucketType.user)
async def remove_role(ctx: commands.Context, member: discord.Member, *, role_name: str):
    """
    Removes a role from a user by role name.
    Requires: Manage Roles permission.
    """
    role = discord.utils.get(ctx.guild.roles, name=role_name)
    if role is None:
        await ctx.send(f"Role `{role_name}` not found.")
        return
    if role >= ctx.guild.me.top_role:
        await ctx.send("I cannot remove a role that is higher than or equal to my top role.")
        return
    if role not in member.roles:
        await ctx.send(f"**{member}** doesn't have the `{role_name}` role.")
        return

    await member.remove_roles(role, reason=f"Removed by {ctx.author}")
    await ctx.send(f"Removed role `{role_name}` from **{member}**.")


# ===================================================================
#  FUN COMMANDS
# ===================================================================

@bot.command(name="roll")
@commands.cooldown(1, 3, commands.BucketType.user)
async def roll(ctx: commands.Context, dice: str = "1d6"):
    """
    Rolls dice in NdS format (e.g. 2d6 = two six-sided dice).
    Default: 1d6. Max: 20d100.
    """
    match = re.match(r"^(\d+)d(\d+)$", dice.lower())
    if not match:
        await ctx.send(f"Invalid format. Use NdS (e.g. `2d6`). Usage: `{config.BOT_PREFIX}roll 2d6`")
        return

    count, sides = int(match.group(1)), int(match.group(2))
    if count < 1 or count > 20 or sides < 2 or sides > 100:
        await ctx.send("Dice count: 1-20, sides: 2-100.")
        return

    rolls = [random.randint(1, sides) for _ in range(count)]
    total = sum(rolls)
    rolls_str = ", ".join(str(r) for r in rolls)
    await ctx.send(f"Rolling **{dice}**: [{rolls_str}] = **{total}**")


@bot.command(name="coinflip", aliases=["flip"])
@commands.cooldown(1, 3, commands.BucketType.user)
async def coinflip(ctx: commands.Context):
    """Flips a coin: Heads or Tails."""
    result = random.choice(["Heads", "Tails"])
    await ctx.send(f"The coin landed on: **{result}**!")


# ===================================================================
#  ECONOMY SYSTEM
# ===================================================================

@bot.command(name="balance", aliases=["bal"])
@commands.cooldown(1, 5, commands.BucketType.user)
async def balance(ctx: commands.Context, member: discord.Member = None):
    """
    Shows your current point balance, or another user's.
    """
    member = member or ctx.author
    bal = db.get_balance(ctx.guild.id, member.id)
    embed = discord.Embed(
        title=f"{member.display_name}'s Balance",
        description=f"**{bal}** points",
        color=discord.Color.green(),
    )
    await ctx.send(embed=embed)


@bot.command(name="daily")
@commands.cooldown(1, 5, commands.BucketType.user)
async def daily(ctx: commands.Context):
    """Claim your daily reward of points (once every 24 hours)."""
    success, remaining = db.claim_daily(ctx.guild.id, ctx.author.id, config.DAILY_REWARD)
    if success:
        new_bal = db.get_balance(ctx.guild.id, ctx.author.id)
        await ctx.send(
            f"You claimed your daily reward of **{config.DAILY_REWARD}** points!\n"
            f"New balance: **{new_bal}** points."
        )
    else:
        await ctx.send(f"You already claimed your daily reward. Try again in **{format_timedelta(remaining)}**.")


# ===================================================================
#  MUSIC COMMANDS
# ===================================================================

@bot.command(name="play")
@commands.cooldown(1, 5, commands.BucketType.user)
async def play(ctx: commands.Context, *, url: str):
    """
    Plays audio from a URL in your voice channel.
    Requires: You must be in a voice channel.
    Requires: ffmpeg installed on the system.
    """
    if not ctx.author.voice or not ctx.author.voice.channel:
        await ctx.send("You need to be in a voice channel to use this command.")
        return

    voice_channel = ctx.author.voice.channel

    # Connect or move to the user's voice channel
    voice_client = ctx.voice_client
    if voice_client is None:
        try:
            voice_client = await voice_channel.connect()
        except discord.ClientException:
            await ctx.send("I'm having trouble connecting to the voice channel.")
            return
    elif voice_client.channel != voice_channel:
        await voice_client.move_to(voice_channel)

    # Stop current playback if any
    if voice_client.is_playing():
        voice_client.stop()

    # Use yt-dlp / youtube_dl via FFmpeg
    ffmpeg_opts = {
        "before_options": "-reconnect 1 -reconnect_streamed 1 -reconnect_delay_max 5",
        "options": "-vn",
    }
    ydl_opts = {
        "format": "bestaudio/best",
        "quiet": True,
        "no_warnings": True,
        "default_search": "auto",
    }

    try:
        import yt_dlp as youtube_dl
    except ImportError:
        try:
            import youtube_dl
        except ImportError:
            await ctx.send("Music playback requires `yt-dlp` or `youtube_dl`. Neither is installed.")
            return

    try:
        with youtube_dl.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(url, download=False)
            if "entries" in info:
                info = info["entries"][0]
            audio_url = info["url"]
            title = info.get("title", "Unknown")
    except Exception as e:
        logger.error("yt-dlp error: %s", e)
        await ctx.send("Failed to extract audio. Make sure the URL is valid.")
        return

    source = discord.FFmpegPCMAudio(audio_url, **ffmpeg_opts)
    voice_client.play(source, after=lambda err: logger.error("Player error: %s", err) if err else None)
    await ctx.send(f"Now playing: **{title}**")


@bot.command(name="pause")
@commands.cooldown(1, 3, commands.BucketType.user)
async def pause(ctx: commands.Context):
    """Pauses the current audio playback."""
    vc = ctx.voice_client
    if vc and vc.is_playing():
        vc.pause()
        await ctx.send("Playback paused.")
    else:
        await ctx.send("Nothing is playing.")


@bot.command(name="resume")
@commands.cooldown(1, 3, commands.BucketType.user)
async def resume(ctx: commands.Context):
    """Resumes paused audio playback."""
    vc = ctx.voice_client
    if vc and vc.is_paused():
        vc.resume()
        await ctx.send("Playback resumed.")
    else:
        await ctx.send("Nothing is paused.")


@bot.command(name="stop")
@commands.cooldown(1, 3, commands.BucketType.user)
async def stop(ctx: commands.Context):
    """Stops playback and disconnects from the voice channel."""
    vc = ctx.voice_client
    if vc:
        vc.stop()
        await vc.disconnect()
        await ctx.send("Disconnected from voice.")
    else:
        await ctx.send("I'm not connected to a voice channel.")


# ===================================================================
#  ENTRY POINT
# ===================================================================

def main():
    if not config.DISCORD_TOKEN:
        logger.error("DISCORD_TOKEN is not set. Create a .env file from .env.example and add your token.")
        return
    bot.run(config.DISCORD_TOKEN, log_handler=None)


if __name__ == "__main__":
    main()
