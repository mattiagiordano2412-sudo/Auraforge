"""Synthetic workout roundtrip. Run with Playwright and optional CHROMIUM executable path."""
from os import getenv
from pathlib import Path
from playwright.sync_api import sync_playwright

key = "fitness_rpg_pwa_v2_fixed"
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=getenv("CHROMIUM"))
    page = browser.new_page(viewport=dict(width=393,height=852),is_mobile=True,has_touch=True,reduced_motion="reduce")
    page.set_default_timeout(2200)
    errors = []
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    page.route("https://**/*", lambda route: route.abort())
    page.goto((Path(__file__).resolve().parents[1]/"App/Web/index.html").as_uri())
    page.evaluate("""k=>localStorage.setItem(k,JSON.stringify({schema:1,meals:[],targets:{kcal:2100},onboardingCompleted:true,name:'Demo',profile:{name:'Demo',age:24}}))""",key)
    page.reload()
    def state(suffix=""):
        return page.evaluate("k=>JSON.parse(localStorage.getItem(k))",key+suffix)
    def control(action, extra=""):
        return page.locator(f'[data-a="{action}"]'+extra).first
    def click(action, extra=""):
        control(action,extra).click()
    try:
        click("tab",'[data-id="allenamento"]')
        click("gymMinutes",'[data-n="30"]')
        click("gymGenerate")
        click("gymWeek")
        click("gymViewDay",'[data-n="1"]')
        plan=state()["gymPlan"]
        assert plan["minutes"]==30
        click("startWorkout")
        sets=rests=cardio=0
        for step in range(90):
            if control("saveWorkout").is_visible():
                break
            if control("skipRest").is_visible():
                if not rests:
                    click("pauseRest")
                    click("moreRest")
                    click("lessRest")
                    click("pauseRest")
                click("skipRest")
                rests+=1
            elif control("cardioToggle").is_visible():
                click("cardioToggle")
                page.wait_for_timeout(1100)
                click("cardioDone")
                cardio+=1
                sets+=1
            else:
                if not sets and control("repsMore").is_visible():
                    click("repsMore")
                click("doneSet")
                sets+=1
        assert sets>1 and rests>0
        assert control("saveWorkout").is_visible()
        assert len(state("-session")["logs"])==sets
        click("saveWorkout")
        page.wait_for_function("k=>JSON.parse(localStorage.getItem(k)).workoutArchive?.length===1",arg=key)
        saved=state()
        assert saved["workoutDone"] and saved["baseXp"]>0
        assert len(saved["workoutArchive"][0]["setsLogged"])==sets
        assert any(m["xp"]>0 for m in saved["muscleLevels"].values())
        page.reload()
        click("tab",'[data-id="allenamento"]')
        assert control("gymWeek").is_visible()
        for field in ("gymPlan","workoutArchive","muscleLevels","baseXp"):
            assert state()[field]==saved[field],field
        assert not errors,errors
        print("WORKOUT_UI_OK",sets,"sets",rests,"rests",cardio,"cardio")
    except Exception:
        print(errors,page.inner_text("#screen")[:480],page.inner_text("#toast"))
        raise
    finally:
        browser.close()
