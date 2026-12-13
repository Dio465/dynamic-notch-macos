.PHONY: app test clean

app:
	./scripts/build-app.sh

test:
	swift test

clean:
	rm -rf .build dist
