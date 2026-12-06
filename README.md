# KPN Auction — KPN Premier League S2

React + Vite + Supabase auction console.

## Setup
1. Install Node.js 20.19+ or 22.12+.
2. Copy `.env.example` to `.env.local`.
3. Set `VITE_SUPABASE_PUBLISHABLE_KEY` to the project's publishable key from Supabase Settings → API Keys. The project URL is already filled.
4. Run `npm install`, then `npm run dev`.

Never use a service-role/secret key in this frontend.

## Features
- Operator/team email-password login with profile-role dashboard
- Realtime subscriptions for players, teams, bids and auction state
- Player list, image upload (5 MB limit), CSV import
- Team creation and purse adjustment
- Team bidding through the `place_bid` RPC
- Operator sale/unsold close through `close_player_auction`
- Settings, reports, CSV export and projector display

## CSV
Player import expects a `name` header. Optional headers: `category`, `phone`, `captain` or `is_captain`.

## Team login linking
Create each team login in Supabase Authentication, create its `profiles` row with `role='team'`, and set that user's UUID in `teams.user_id`. The app intentionally does not expose privileged Auth administration or service keys. Team creation here creates the team record only; linking login credentials remains an operator-side secure Supabase Auth step.

## Before tournament day
Validate database column names, test using a separate team account, verify Realtime publication, and test bidding/closing with two devices. This is a frontend starter package and has not yet been deployed or end-to-end tested against real team accounts.
