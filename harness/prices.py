"""List prices, USD per 1M tokens: (input, cached input, output). Read 2026-12-06 from the providers' pages.

DeepSeek (api-docs.deepseek.com, Models & Pricing): peak rates; off-peak is half. Peak is 01:00-04:00 and 06:00-10:00
UTC, Monday to Friday. Subconscious (subconscious.dev/pricing): one rate. Marathon bills only the tokens left after
its runtime compression, and reports those in usage, so its usage times its rate is its bill.
"""

PRICES = {
    "deepseek-flash": (0.30, 0.006, 1.20),
    "subconscious/deepseek-v4.1-flash-1017": (0.27, 0.0063, 1.08),
    "subconscious/deepseek-v4.1-flash-marathon": (0.30, 0.007, 1.20),
}


def model_key(model):
    """deepseek-flash[1m] (DeepSeek's own Claude Code setting) is billed as deepseek-flash."""
    return (model or "").split("[")[0]


def cost(model, uncached_in, cached_in, out):
    p = PRICES.get(model_key(model))
    if not p:
        return None
    return (uncached_in * p[0] + cached_in * p[1] + out * p[2]) / 1e6
