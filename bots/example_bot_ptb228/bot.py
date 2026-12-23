"""
Second example Telegram bot skeleton, pinned to python-telegram-bot 22.8.

This exists next to bots/example_bot (pinned to PTB 22.7) purely to show
that two bots can run different python-telegram-bot versions at the same
time on this host, each in its own venv, with zero dependency conflicts.

Delete this example, or leave the ".disabled" file in place, once you no
longer need it as a reference.
"""
import logging
import os

from dotenv import load_dotenv
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

load_dotenv()

logging.basicConfig(
    format="%(asctime)s - %(name)s - %(levelname)s - %(message)s",
    level=logging.INFO,
)
logger = logging.getLogger(__name__)

BOT_TOKEN = os.getenv("BOT_TOKEN")


async def start(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    await update.message.reply_text("Hello! This example bot (PTB 22.8) is alive.")


def main() -> None:
    if not BOT_TOKEN:
        logger.error(
            "BOT_TOKEN is not set. Create a .env file next to bot.py "
            "with BOT_TOKEN=your_token_here, or leave this bot's folder "
            "in a .disabled state until it's configured."
        )
        return

    application = Application.builder().token(BOT_TOKEN).build()
    application.add_handler(CommandHandler("start", start))

    logger.info("Starting example_bot_ptb228 (polling)...")
    application.run_polling(allowed_updates=Update.ALL_TYPES)


if __name__ == "__main__":
    main()
