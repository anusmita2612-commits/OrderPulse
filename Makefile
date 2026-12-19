.PHONY: data train eval serve test lint typecheck all

data:
	python -m orderpulse.data.enrich

train:
	python -m orderpulse.models.trainer

eval:
	python -m orderpulse.evaluation.model_eval

serve:
	uvicorn orderpulse.api.main:app --reload

test:
	pytest

lint:
	ruff format --check .
	ruff check .

typecheck:
	mypy --strict orderpulse/

all: data train eval test lint typecheck
