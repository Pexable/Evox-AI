from typing import Any, Dict, List, Tuple


def detect_voice_command(text: str) -> Dict[str, Any]:
    normalized = text.strip().lower()
    if "ক্যামেরা অন" in text or "camera on" in normalized or "open camera" in normalized:
        return {
            "triggered": True,
            "intent": "OPEN_CAMERA",
            "required_permission": "CAMERA",
            "message_bn": "ক্যামেরা অন করার কমান্ড পাওয়া গেছে।",
        }
    return {"triggered": False, "intent": None, "required_permission": None}


def build_coxs_bazar_plan(
    destination: str = "Cox's Bazar",
    travelers: int = 2,
    days: int = 3,
    budget_bdt: int = 25000,
    transport_preference: str = "bus_or_train",
    seat_preference: str = "window_and_legroom",
) -> Tuple[List[Dict[str, Any]], bool]:
    steps = [
        {
            "step": 1,
            "phase": "Transport & Seat Selection",
            "details": (
                f"Compare AC/Non-AC sleeper/business-class bus or Cox's Bazar Express train for {travelers} travelers. "
                f"Seat rationale ({seat_preference}): middle-front rows for lower vibration, window seats for coastal/scenic views, "
                "and aisle/front bulkhead access for legroom and easy movement."
            ),
            "estimated_cost_bdt": int(budget_bdt * 0.25),
        },
        {
            "step": 2,
            "phase": "Accommodation & Budget Allocation",
            "details": (
                f"Allocate ~35% of BDT {budget_bdt} for {max(1, days - 1)} nights near Kolatoli/Sugandha/Marine Drive, "
                "~25% for meals/seafood, and ~15% for local transport & buffer."
            ),
            "estimated_cost_bdt": int(budget_bdt * 0.35),
        },
        {
            "step": 3,
            "phase": "Day-by-Day Itinerary",
            "details": (
                f"Build a {days}-day balanced schedule covering Laboni/Sugandha beach sunrise/sunset, "
                "Marine Drive scenic drive, Inani & Himchori, with rest windows."
            ),
            "estimated_cost_bdt": int(budget_bdt * 0.40),
        },
        {
            "step": 4,
            "phase": "Booking Confirmation Gate",
            "details": (
                "Prepare seat/hotel selection summary and pause before any ticket purchase or payment "
                "until explicit user confirmation is received."
            ),
            "estimated_cost_bdt": 0,
        },
    ]
    return steps, True


def extract_self_learning_updates(user_message: str) -> List[str]:
    learned: List[str] = []
    msg = user_message.strip()
    if any(k in msg.lower() for k in ["prefer", "always", "never", "পছন্দ", "সবসময়", "কখনো না"]):
        learned.append(f"Preference/Rule noted from interaction: {msg[:180]}")
    if "কক্সবাজার" in msg or "cox" in msg.lower():
        learned.append("Travel interest recorded: Cox's Bazar itinerary & seat/transport planning.")
    return learned
