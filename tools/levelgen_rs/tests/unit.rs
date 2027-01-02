use levelgen_rs::geometry::{self, Point};
use levelgen_rs::level::{build_feed, Level};
use levelgen_rs::rules;
use levelgen_rs::trig;
use serde_json::json;

#[test]
fn trig_and_round_div_match_fixed_point_rules() {
    assert_eq!(trig::cos_fp(0), 65536);
    assert_eq!(trig::sin_fp(0), 0);
    assert_eq!(trig::cos_fp(90), 0);
    assert_eq!(trig::sin_fp(90), 65536);
    assert_eq!(trig::cos_fp(-90), 0);
    assert_eq!(trig::sin_fp(-90), -65536);

    assert_eq!(geometry::round_div(5, 2), 3);
    assert_eq!(geometry::round_div(-5, 2), -3);
    assert_eq!(geometry::round_div(3, 2), 2);
    assert_eq!(geometry::round_div(-3, 2), -2);
    assert_eq!(geometry::round_div(7, 0), 0);
}

#[test]
fn feed_builds_with_pattern_and_empty_queue_fallback() {
    let queues = vec![
        vec!["color-1".to_owned(), "color-2".to_owned()],
        vec!["color-3".to_owned()],
    ];
    let (stream, sources) = build_feed(&queues, &[0, 1]);
    assert_eq!(stream, vec!["color-1", "color-3", "color-2"]);
    assert_eq!(sources, vec![0, 1, 0]);

    let (stream2, sources2) = build_feed(&queues, &[1]);
    assert_eq!(stream2, vec!["color-3", "color-1", "color-2"]);
    assert_eq!(sources2, vec![1, 0, 0]);

    let (empty, empty_sources) = build_feed(&[], &[0]);
    assert!(empty.is_empty());
    assert!(empty_sources.is_empty());
}

#[test]
fn sat_and_convex_hull_use_integer_geometry() {
    let square = vec![
        Point::new(0, 0),
        Point::new(10, 0),
        Point::new(10, 10),
        Point::new(0, 10),
    ];
    let moved = geometry::translate_polygon(&square, 10, 0);
    assert!(geometry::polygons_intersect_closed(&square, &moved));
    assert!(!geometry::polygons_overlap_positive(&square, &moved));

    let shifted = geometry::translate_polygon(&square, 11, 0);
    assert!(!geometry::polygons_intersect_closed(&square, &shifted));

    let hull = geometry::convex_hull(&square);
    assert_eq!(hull.len(), 4);
}

#[test]
fn level_parse_feed_blockers_and_canonical_key() {
    let data = json!({
        "id": "test-level",
        "title": "Test Level",
        "tier": "common",
        "rulesVersion": 2,
        "schemaVersion": 2,
        "colors": ["color-1"],
        "garage": {"width": 1000, "height": 700},
        "feed": {"pattern": [0], "queues": [["color-1", "color-1", "color-1", "color-1"]]},
        "waitingSlots": 1,
        "parkingBays": 1,
        "vehicles": [
            {
                "id": "v0", "type": "car", "color": "color-1", "capacity": 4,
                "pose": {"x": 100, "y": 100, "angle": 0, "length": 170, "width": 75},
                "exitPaths": ["v1"]
            },
            {
                "id": "v1", "type": "car", "color": "color-1", "capacity": 4,
                "pose": {"x": 200, "y": 100, "angle": 0, "length": 170, "width": 75},
                "exitPaths": []
            }
        ]
    });
    let level = Level::from_json(&data).expect("parse test level");
    assert_eq!(level.feed_stream, vec!["color-1"; 4]);
    assert_eq!(level.vehicles[0].blocker_mask, 0b10);
    assert_eq!(level.vehicles[1].blocker_mask, 0);
    let initial = rules::initial_state(&level);
    assert_eq!(rules::canonical_key(&level, &initial), "g3|f1|w7:color-1|p|a");
    assert_eq!(rules::legal_vehicle_indices_structural(&level, &initial), vec![1]);
}

#[test]
fn canonical_base_score_is_bounded_and_matches_gdscript() {
    use levelgen_rs::metrics::base_score_from_metrics;
    use std::collections::BTreeMap;

    let map = |pairs: &[(&str, i64)]| -> BTreeMap<String, i64> {
        pairs.iter().map(|(k, v)| ((*k).to_owned(), *v)).collect()
    };
    assert_eq!(base_score_from_metrics(&map(&[])), 1000);
    let ui = map(&[
        ("legalFirstMoves", 3), ("winningFirstMoves", 3), ("losingFirstMoves", 0),
        ("reachableStates", 85), ("winningStates", 42), ("losingStates", 43),
        ("decisionStates", 41), ("forcedStates", 19), ("trapStates", 27),
        ("autoFinishStates", 1), ("maxSolutionDepth", 6),
    ]);
    assert_eq!(base_score_from_metrics(&ui), 4712);
    let epic = map(&[
        ("legalFirstMoves", 3), ("winningFirstMoves", 3), ("losingFirstMoves", 0),
        ("reachableStates", 1541), ("winningStates", 150), ("losingStates", 1391),
        ("decisionStates", 149), ("forcedStates", 113), ("trapStates", 76),
        ("autoFinishStates", 33), ("maxSolutionDepth", 12),
    ]);
    assert_eq!(base_score_from_metrics(&epic), 4547);
    let huge = map(&[
        ("legalFirstMoves", 1000000000), ("winningFirstMoves", 1), ("losingFirstMoves", 999999999),
        ("reachableStates", 1000000001), ("winningStates", 1), ("losingStates", 1000000000),
        ("decisionStates", 1000000000), ("forcedStates", 1000000000), ("trapStates", 1000000000),
        ("autoFinishStates", 0), ("maxSolutionDepth", 1000),
    ]);
    assert_eq!(base_score_from_metrics(&huge), 9100);
    let score = base_score_from_metrics(&huge);
    assert!((100..=10000).contains(&score));
}
