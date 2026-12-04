.PHONY: app run test clean

app:
	./Scripts/make-app.sh

run: app
	open "build/sMD Editor.app"

test:
	swift test

clean:
	rm -rf build .build
