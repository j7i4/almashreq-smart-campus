"""receipt counter for concurrency-safe receipt numbering

Revision ID: b7c2e91f4a03
Revises: a00f5cd401d7
Create Date: 2026-12-21

يضيف جدول receipt_counters (صف واحد) يُقفل بـ FOR UPDATE عند إصدار
كل وصل، بدل حساب الرقم من COUNT(*) الذي يتكرر مع التأكيدات المتزامنة.
يُهيَّأ العدّاد من أكبر رقم وصل موجود حتى لا يصطدم بأرقام سابقة.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "b7c2e91f4a03"
down_revision: Union[str, Sequence[str], None] = "a00f5cd401d7"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "receipt_counters",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("next_value", sa.Integer(), nullable=False),
    )
    bind = op.get_bind()
    highest = 0
    for (number,) in bind.execute(sa.text("SELECT receipt_number FROM receipts")):
        suffix = str(number).rsplit("-", 1)[-1]
        if suffix.isdigit():
            highest = max(highest, int(suffix))
    bind.execute(
        sa.text("INSERT INTO receipt_counters (id, next_value) VALUES (1, :next)"),
        {"next": highest + 1},
    )


def downgrade() -> None:
    op.drop_table("receipt_counters")
