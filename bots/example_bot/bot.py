"""
Example Telegram bot skeleton (python-telegram-bot 22.x, async).

This is a template, not a real bot - it demonstrates the expected
structure for anything you drop into ~/bots/<name>/. Replace the
logic below with your own bot and set BOT_TOKEN via a .env file or
environment variable (never hard-code the token).

Delete this example, or put a ".disabled" file next to it, once you
add your own bots so it doesn't count against startup.
"""
import logging
import os

from dotenv import load_dotenv
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

load_dotenv()  # loads variables from a local .env file, if present

logging.basicConfig(
    format="%(asctime)s - %(name)s - %(levelname)s - %(message)s",
    level=logging.INFO,
)
logger = logging.getLogger(__name__)

BOT_TOKEN = os.getenv("BOT_TOKEN")


async def start(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    await update.message.reply_text("Hello! This example bot is alive.")


def main() -> None:
    if not BOT_TOKEN:
        logger.error(
            "BOT_TOKEN is not set. Create a .env file next to bot.py "
            "with BOT_TOKEN=your_token_here, or put this bot's folder "
            "into a .disabled state until it's configured."
        )
        return

    application = Application.builder().token(BOT_TOKEN).build()
    application.add_handler(CommandHandler("start", start))

    logger.info("Starting example_bot (polling)...")
    application.run_polling(allowed_updates=Update.ALL_TYPES)


if __name__ == "__main__":
    main()
